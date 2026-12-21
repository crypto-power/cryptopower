import Flutter
import Flutterbridge
import UIKit
import BackgroundTasks
import UserNotifications

// A separate object keeps the Go listener from retaining the app delegate.
private final class TransactionAlerts: NSObject, FlutterbridgeTransactionNotifierProtocol {
  static let identifier = "wallet.transaction"

  func notifyTransaction() {
    DispatchQueue.main.async {
      guard UIApplication.shared.applicationState != .active else { return }
      let content = UNMutableNotificationContent()
      content.title = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "CryptoPower"
      content.body = "New wallet transaction"
      content.sound = .default
      UNUserNotificationCenter.current().add(
        UNNotificationRequest(identifier: Self.identifier, content: content, trigger: nil))
    }
  }
}

// Keep the system progress bar and its lock-screen text on the same scale.
// Parallel wallets finish when the slowest wallet is done.
struct SyncDisplay {
  static let title = "Sync in Progress…"
  static let total = 100_000
  private var units = 0
  private var count = 0
  private var longest = 0
  private var estimating = false
  private var offline = false

  mutating func add(_ status: [String: Any]) {
    count += 1
    if status["synced"] as? Bool == true && status["rescanning"] as? Bool != true {
      units += Self.total
      return
    }
    let progress = status["syncProgressUnits"] as? Int ?? 0
    units += min(Self.total - 1, max(0, progress))
    if (status["peers"] as? Int ?? 0) == 0 { offline = true }
    let seconds = status["syncRemainingSeconds"] as? Int ?? 0
    if seconds <= 0 { estimating = true }
    longest = max(longest, seconds)
  }

  var completed: Int { units / max(count, 1) }
  var subtitle: String {
    let percent = completed / 1000
    if percent == 100 { return "100% completed." }
    if offline { return "\(percent)% completed, connecting to peers…" }
    if estimating || longest == 0 { return "\(percent)% completed, estimating time…" }
    let time = longest < 60 ? "less than 1 min" : "\(1 + (longest - 1) / 60) min"
    return "\(percent)% completed, \(time) remaining."
  }
}

// A wallet can briefly report neither syncing nor synced while SPV reconnects.
// Count consecutive misses per wallet, so another wallet's progress cannot
// conceal a stalled one. Never infer successful completion from an idle state.
struct SyncRetry {
  private var misses = [Int: Int]()
  enum Decision { case complete, active, reconnect, wait, stopped, failed }

  mutating func observe(_ id: Int, _ status: [String: Any]?) -> Decision {
    if status?["synced"] as? Bool == true && status?["rescanning"] as? Bool != true {
      misses[id] = nil
      return .complete
    }
    if status?["autoSync"] as? Bool == false {
      misses[id] = nil
      return .stopped
    }
    if status?["syncing"] as? Bool == true || status?["rescanning"] as? Bool == true {
      misses[id] = nil
      return .active
    }
    let n = (misses[id] ?? 0) + 1
    misses[id] = n
    if n >= 8 { return .failed }
    return (n == 2 || n == 5) && status?["autoSync"] as? Bool == true ? .reconnect : .wait
  }
}

@main
@objc class AppDelegate: FlutterAppDelegate {
  private let walletQueue = DispatchQueue(label: "cryptopower.wallet")
  private var service: FlutterbridgeService?
  private var privacyCover: UIView?

  // Hide wallet and recovery screens before iOS captures its app-switcher image.
  override func applicationWillResignActive(_ application: UIApplication) {
    if let window = window, privacyCover == nil {
      let cover = UIView(frame: window.bounds)
      cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      cover.backgroundColor = .systemBackground
      cover.isAccessibilityElement = true
      cover.accessibilityLabel = "CryptoPower"
      window.addSubview(cover)
      privacyCover = cover
    }
    super.applicationWillResignActive(application)
  }

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    registerSync()
    GeneratedPluginRegistrant.register(with: self)
    guard let controller = window?.rootViewController as? FlutterViewController else { return false }
    let channel = FlutterMethodChannel(
      name: "com.dreacotdigital.cryptopower_flutter/wallet",
      binaryMessenger: controller.binaryMessenger)
    channel.setMethodCallHandler { [weak self] call, reply in
      guard let self = self else { return }
      if call.method == "requestTransactionAlerts" {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
          DispatchQueue.main.async { reply(granted) }
        }
        return
      }
      if call.method == "transactionAlertsAllowed" {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
          let granted = settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
          DispatchQueue.main.async { reply(granted) }
        }
        return
      }
      self.walletQueue.async {
        let value = self.handle(call)
        DispatchQueue.main.async { reply(value) }
      }
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  private func handle(_ call: FlutterMethodCall) -> Any? {
    let failure = FlutterError(code: "wallet", message: "Wallet backend request failed", details: nil)
    switch call.method {
    case "initialize":
      guard service == nil, let network = call.arguments as? String else { return failure }
      do {
        var root = try FileManager.default.url(for: .applicationSupportDirectory,
          in: .userDomainMask, appropriateFor: nil, create: true)
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try root.setResourceValues(flags)
        var error: NSError?
        service = FlutterbridgeNewService(root.path, network, &error)
        if service == nil { return failure }
        service?.setTransactionNotifier(TransactionAlerts())
        return nil
      } catch { return failure }
    case "call":
      guard let wallet = service, let payload = call.arguments as? String else { return failure }
      let reply = wallet.call(payload)
      if payload.contains("setWalletAutoSync") || payload.contains("resumeSync") ||
          payload.contains("walletActivity"),
         let request = try? JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any],
         let method = request["method"] as? String,
         ["setWalletAutoSync", "resumeSync", "walletActivity"].contains(method),
         let params = request["params"] as? [String: Any], let id = params["walletId"] as? Int,
         let response = try? JSONSerialization.jsonObject(with: Data(reply.utf8)) as? [String: Any],
         let result = response["result"] as? [String: Any] {
        let active = result["autoSync"] as? Bool == true && result["synced"] as? Bool != true &&
          (method == "setWalletAutoSync" || result["syncing"] as? Bool == true)
        DispatchQueue.main.async {
          if method == "setWalletAutoSync" || (active && !self.syncing.contains(id)) {
            self.observeSync(id, enabled: active, userStarted: method == "setWalletAutoSync")
          }
        }
      }
      return reply
    case "close":
      DispatchQueue.main.async { self.finishSync(success: false) }
      service?.setTransactionNotifier(nil)
      service?.close()
      service = nil
      return nil
    default: return FlutterMethodNotImplemented
    }
  }

  // All task lifecycle state lives on the main queue. Wallet calls stay on
  // walletQueue so progress checks cannot race a lock, deletion or shutdown.
  private var syncing = Set<Int>()
  private var completedWallets = Set<Int>()
  private var poll: Timer?
  private var checking = false
  private var retry = SyncRetry()
  private var generation = 0
  private var grace = UIBackgroundTaskIdentifier.invalid
  private var continued: BGTask?
  private var submitted = false
  private var pendingStart = false
  private var registered = false
  private let syncID = Bundle.main.bundleIdentifier! + ".sync.active"

  private func registerSync() {
    #if compiler(>=6.2)
    if #available(iOS 26.0, *) {
      registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: syncID, using: .main) {
        [weak self] task in
        guard let self, let task = task as? BGContinuedProcessingTask,
              self.submitted, !self.syncing.isEmpty else {
          task.setTaskCompleted(success: false)
          return
        }
        self.submitted = false
        self.continued = task
        task.progress.totalUnitCount = Int64(SyncDisplay.total)
        task.expirationHandler = { [weak self, weak task] in
          DispatchQueue.main.async {
            guard let self, let task, self.continued === task else { return }
            self.finishSync(success: false)
          }
        }
        self.endGrace()
        self.checkProgress()
      }
    }
    #endif
  }

  private func observeSync(_ id: Int, enabled: Bool, userStarted: Bool) {
    generation &+= 1
    if !enabled {
      syncing.remove(id)
      if syncing.isEmpty { finishSync(success: false) }
      return
    }
    completedWallets.remove(id)
    syncing.insert(id)
    if poll == nil {
      poll = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in
        self?.checkProgress()
      }
    }
    if userStarted {
      pendingStart = continued == nil && !submitted
      submitIfActive()
    }
  }

  override func applicationDidBecomeActive(_ application: UIApplication) {
    UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [TransactionAlerts.identifier])
    privacyCover?.removeFromSuperview()
    privacyCover = nil
    super.applicationDidBecomeActive(application)
    submitIfActive()
  }

  private func submitIfActive() {
    #if compiler(>=6.2)
    if #available(iOS 26.0, *), pendingStart, registered, continued == nil, !submitted,
       UIApplication.shared.applicationState == .active {
      pendingStart = false
      let request = BGContinuedProcessingTaskRequest(identifier: syncID,
        title: SyncDisplay.title, subtitle: SyncDisplay().subtitle)
      request.strategy = .fail
      do {
        try BGTaskScheduler.shared.submit(request)
        submitted = true
      } catch {
        // If the system declines, allow the ordinary bounded background window.
        submitted = false
      }
    }
    #endif
  }

  private func checkProgress() {
    guard !checking, !syncing.isEmpty else { return }
    checking = true
    let ids = syncing
    let done = completedWallets
    let session = generation
    let previous = retry
    walletQueue.async { [weak self] in
      guard let self else { return }
      var finished = Set<Int>()
      var display = SyncDisplay()
      var retry = previous
      var interrupted = false
      var waiting = false
      for _ in done { display.add(["synced": true]) }
      for id in ids {
        func read(_ method: String) -> [String: Any]? {
          let request = #"{"version":1,"id":"ios-sync","method":"\#(method)","params":{"walletId":\#(id)}}"#
          guard let raw = self.service?.call(request),
                let response = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any]
          else { return nil }
          return response["result"] as? [String: Any]
        }
        let status = read("walletActivity")
        switch retry.observe(id, status) {
        case .complete: finished.insert(id)
        case .active: break
        case .reconnect:
          // The bridge rechecks the persisted auto-sync flag before starting.
          _ = read("resumeSync")
          waiting = true
        case .wait: waiting = true
        case .failed, .stopped: interrupted = true
        }
        if let status { display.add(status) }
      }
      let snapshot = (finished: finished, display: display, failed: interrupted, retry: retry, waiting: waiting)
      DispatchQueue.main.async {
        self.checking = false
        guard self.generation == session, ids == self.syncing else { return }
        self.retry = snapshot.retry
        if snapshot.failed { self.finishSync(success: false); return }
        self.syncing.subtract(snapshot.finished)
        self.completedWallets.formUnion(snapshot.finished)
        // Retain the last valid percentage during a temporary disconnect.
        if snapshot.waiting { return }
        #if compiler(>=6.2)
        if #available(iOS 26.0, *), let task = self.continued as? BGContinuedProcessingTask {
          task.progress.completedUnitCount = Int64(snapshot.display.completed)
          if task.subtitle != snapshot.display.subtitle {
            task.updateTitle(SyncDisplay.title, subtitle: snapshot.display.subtitle)
          }
        }
        #endif
        if self.syncing.isEmpty { self.finishSync(success: true) }
      }
    }
  }

  private func endGrace() {
    if grace != .invalid {
      UIApplication.shared.endBackgroundTask(grace)
      grace = .invalid
    }
  }

  private func finishSync(success: Bool) {
    generation &+= 1
    retry = SyncRetry()
    poll?.invalidate()
    poll = nil
    pendingStart = false
    syncing.removeAll()
    completedWallets.removeAll()
    if submitted {
      BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: syncID)
      submitted = false
    }
    continued?.expirationHandler = nil
    continued?.setTaskCompleted(success: success)
    continued = nil
    endGrace()
  }

  override func applicationDidEnterBackground(_ application: UIApplication) {
    super.applicationDidEnterBackground(application)
    if !syncing.isEmpty && continued == nil && grace == .invalid {
      grace = application.beginBackgroundTask(withName: "Wallet sync") { [weak self] in
        self?.endGrace()
      }
    }
  }

  override func applicationWillEnterForeground(_ application: UIApplication) {
    endGrace()
    super.applicationWillEnterForeground(application)
  }

  override func applicationWillTerminate(_ application: UIApplication) {
    finishSync(success: false)
    walletQueue.sync { service?.close(); service = nil }
    super.applicationWillTerminate(application)
  }
}
