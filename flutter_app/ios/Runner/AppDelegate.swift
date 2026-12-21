import Flutter
import Flutterbridge
import UIKit
import BackgroundTasks

@main
@objc class AppDelegate: FlutterAppDelegate {
  private let walletQueue = DispatchQueue(label: "cryptopower.wallet")
  private var service: FlutterbridgeService?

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
        let active = result["autoSync"] as? Bool == true && result["syncing"] as? Bool == true
        DispatchQueue.main.async {
          if method == "setWalletAutoSync" || (active && !self.syncing.contains(id)) {
            self.observeSync(id, enabled: active, userStarted: method == "setWalletAutoSync")
          }
        }
      }
      return reply
    case "close":
      DispatchQueue.main.async { self.finishSync(success: false) }
      service?.close()
      service = nil
      return nil
    default: return FlutterMethodNotImplemented
    }
  }

  // All task lifecycle state lives on the main queue. Wallet calls stay on
  // walletQueue so progress checks cannot race a lock, deletion or shutdown.
  private var syncing = Set<Int>()
  private var poll: Timer?
  private var checking = false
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
        task.progress.totalUnitCount = 100_000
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
    if !enabled {
      syncing.remove(id)
      if syncing.isEmpty { finishSync(success: false) }
      return
    }
    syncing.insert(id)
    if poll == nil {
      poll = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in
        self?.checkProgress()
      }
    }
    if userStarted {
      pendingStart = true
      submitIfActive()
    }
  }

  override func applicationDidBecomeActive(_ application: UIApplication) {
    super.applicationDidBecomeActive(application)
    submitIfActive()
  }

  private func submitIfActive() {
    #if compiler(>=6.2)
    if #available(iOS 26.0, *), pendingStart, registered, continued == nil, !submitted,
       UIApplication.shared.applicationState == .active {
      pendingStart = false
      let request = BGContinuedProcessingTaskRequest(identifier: syncID,
        title: "CryptoPower", subtitle: "Syncing blockchain data")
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
    walletQueue.async { [weak self] in
      guard let self else { return }
      var finished = Set<Int>()
      var progress = 0
      var failed = false
      for id in ids {
        let request = #"{"version":1,"id":"ios-sync","method":"walletActivity","params":{"walletId":\#(id)}}"#
        guard let raw = self.service?.call(request),
              let response = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any],
              let result = response["result"] as? [String: Any] else {
          failed = true
          break
        }
        if result["synced"] as? Bool == true {
          finished.insert(id)
          progress += 100_000
        } else if result["autoSync"] as? Bool != true || result["syncing"] as? Bool != true {
          failed = true
          break
        } else {
          // Initial header sync can take minutes to advance one whole percent.
          // Report actual work and reserve the final unit for wallet completion.
          if let height = result["syncHeight"] as? Int,
             let target = result["syncTarget"] as? Int, target > 0 {
            progress += min(99_999, max(0, height) * 100_000 / target)
          } else if (result["peers"] as? Int ?? 0) > 0 {
            progress += max(0, min(99, result["progress"] as? Int ?? 0)) * 1000
          }
        }
      }
      let snapshot = (finished, progress / ids.count, failed)
      DispatchQueue.main.async {
        self.checking = false
        guard ids == self.syncing else { return }
        self.syncing.subtract(snapshot.0)
        #if compiler(>=6.2)
        if #available(iOS 26.0, *), let task = self.continued as? BGContinuedProcessingTask {
          task.progress.completedUnitCount = max(task.progress.completedUnitCount, Int64(snapshot.1))
        }
        #endif
        if self.syncing.isEmpty || snapshot.2 { self.finishSync(success: !snapshot.2) }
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
    poll?.invalidate()
    poll = nil
    pendingStart = false
    syncing.removeAll()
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
