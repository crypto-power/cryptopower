import Flutter
import Flutterbridge
import UIKit
import CryptoKit
import Security
import LocalAuthentication
import BackgroundTasks
import UserNotifications

// A separate object keeps the Go listener from retaining the app delegate.
private final class TransactionAlerts: NSObject, FlutterbridgeTransactionNotifierProtocol {
  static let identifier = "wallet.transaction"

  func notifyTransaction() {
    DispatchQueue.main.async {
      guard UIApplication.shared.applicationState != .active else { return }
      let content = UNMutableNotificationContent()
      content.title = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Dreacot Wallet"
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

// A monitored wallet may be syncing without a continued-processing request.
enum SyncRequestState {
  case idle, pending, submitted, failed

  var status: String? {
    switch self {
    case .idle: return nil
    case .pending, .submitted: return "pending"
    case .failed: return "failed"
    }
  }
}

struct BackgroundSyncPreference {
  let defaults: UserDefaults
  private let key = "wallet.backgroundSyncEnabled"

  var enabled: Bool {
    get { defaults.object(forKey: key) as? Bool ?? true }
    nonmutating set { defaults.set(newValue, forKey: key) }
  }
}

// Only an explicit user action can request continued processing. Polling
// may rediscover ongoing work, but must never submit another system task.
enum SyncObservation: Equatable {
  case start(Int), stop(Int), monitor(Int)

  static func parse(_ payload: String, _ reply: String) -> SyncObservation? {
    let methods = ["startRescan", "cancelRescan", "setWalletAutoSync", "resumeSync", "walletActivity"]
    guard methods.contains(where: { payload.contains($0) }),
          let request = try? JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any],
          let method = request["method"] as? String, methods.contains(method),
          let params = request["params"] as? [String: Any], let id = params["walletId"] as? Int,
          let requestID = request["id"] as? String,
          let response = try? JSONSerialization.jsonObject(with: Data(reply.utf8)) as? [String: Any],
          response["id"] as? String == requestID, response["error"] == nil else { return nil }

    // The bridge omits result for successful rescan commands.
    if method == "startRescan" { return .start(id) }
    if method == "cancelRescan" { return .stop(id) }
    guard let status = response["result"] as? [String: Any] else { return nil }
    let enabled = status["autoSync"] as? Bool == true && status["synced"] as? Bool != true
    if method == "setWalletAutoSync" { return enabled ? .start(id) : .stop(id) }
    if status["rescanning"] as? Bool == true || (enabled && status["syncing"] as? Bool == true) {
      return .monitor(id)
    }
    return nil
  }
}

// A wallet can briefly report neither syncing nor synced while SPV reconnects.
// Count consecutive misses per wallet, so another wallet's progress cannot
// conceal a stalled one. Never infer successful completion from an idle state.
struct SyncRetry {
  private var misses = [Int: Int]()
  mutating func reset(_ id: Int) { misses[id] = nil }
  enum Decision { case complete, active, reconnect, wait, stopped, failed }

  mutating func observe(_ id: Int, _ status: [String: Any]?) -> Decision {
    if status?["synced"] as? Bool == true && status?["rescanning"] as? Bool != true {
      misses[id] = nil
      return .complete
    }
    if status?["rescanning"] as? Bool == true {
      misses[id] = nil
      return .active
    }
    if status?["autoSync"] as? Bool == false {
      misses[id] = nil
      return .stopped
    }
    if status?["syncing"] as? Bool == true {
      misses[id] = nil
      return .active
    }
    let n = (misses[id] ?? 0) + 1
    misses[id] = n
    if n >= 30 { return .failed }
    return [2, 5, 10, 20].contains(n) && status?["autoSync"] as? Bool == true ? .reconnect : .wait
  }
}

// Keep a disconnected wallet's last known units while its peers advance.
// Continue checking exhausted wallets for recovery until the others finish.
struct SyncBatch {
  private var retry = SyncRetry()
  private var units = [Int: Int]()
  private(set) var finished = Set<Int>()
  private(set) var exhausted = Set<Int>()
  private(set) var display = SyncDisplay()

  mutating func reset(_ id: Int) {
    retry.reset(id)
    units[id] = nil
    finished.remove(id)
    exhausted.remove(id)
  }

  mutating func poll(_ ids: Set<Int>, read: (Int, String) -> [String: Any]?) {
    display = SyncDisplay()
    for _ in finished { display.add(["synced": true]) }
    for id in ids.subtracting(finished) {
      var status = read(id, "walletActivity")
      var decision = retry.observe(id, status)
      if decision == .reconnect, let resumed = read(id, "resumeSync"),
         resumed["syncing"] as? Bool == true || resumed["synced"] as? Bool == true ||
         resumed["rescanning"] as? Bool == true || resumed["autoSync"] as? Bool == false {
        status = resumed
        decision = retry.observe(id, resumed)
      }
      exhausted.remove(id)
      switch decision {
      case .complete:
        finished.insert(id)
        display.add(["synced": true])
      case .active:
        units[id] = status?["syncProgressUnits"] as? Int
        display.add(status ?? [:])
      case .failed, .stopped:
        exhausted.insert(id)
        fallthrough
      case .wait, .reconnect:
        display.add(["syncProgressUnits": units[id] ?? 0, "peers": 0])
      }
    }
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
      cover.accessibilityLabel = "Dreacot Wallet"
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
      if call.method == "backgroundSyncEnabled" {
        if let enabled = call.arguments as? Bool {
          self.backgroundSync.enabled = enabled
          if !enabled { self.finishSync(success: false) }
        }
        reply(self.backgroundSync.enabled)
        return
      }
      if call.method == "backgroundSyncStatus" {
        guard self.backgroundSync.enabled, let id = call.arguments as? Int,
              self.syncing.contains(id) else {
          reply(nil)
          return
        }
        reply(self.continued != nil ? "active" : self.syncRequest.status)
        return
      }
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
    if call.method.hasPrefix("passcode.") {
      return WalletPasscode.handle(call)
    }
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
      if let event = SyncObservation.parse(payload, reply) {
        DispatchQueue.main.async {
          switch event {
          case .start(let id): self.observeSync(id, enabled: true, userStarted: true)
          case .stop(let id): self.observeSync(id, enabled: false, userStarted: false)
          case .monitor(let id):
            if !self.syncing.contains(id) {
              self.observeSync(id, enabled: true, userStarted: false)
            }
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
  private let backgroundSync = BackgroundSyncPreference(defaults: .standard)
  private var syncing = Set<Int>()
  private var batch = SyncBatch()
  private var poll: Timer?
  private var checking = false
  private var generation = 0
  private var grace = UIBackgroundTaskIdentifier.invalid
  private var continued: BGTask?
  private var syncRequest: SyncRequestState = .idle
  private var registered = false
  private let syncID = Bundle.main.bundleIdentifier! + ".sync.active"

  private func registerSync() {
    #if compiler(>=6.2)
    if #available(iOS 26.0, *) {
      registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: syncID, using: .main) {
        [weak self] task in
        guard let self, let task = task as? BGContinuedProcessingTask,
              self.backgroundSync.enabled, self.syncRequest == .submitted, !self.syncing.isEmpty else {
          task.setTaskCompleted(success: false)
          return
        }
        self.syncRequest = .idle
        self.continued = task
        task.progress.totalUnitCount = Int64(SyncDisplay.total)
        task.expirationHandler = { [weak self, weak task] in
          DispatchQueue.main.async {
            guard let self, let task, self.continued === task else { return }
            NSLog("Wallet background sync expired or was cancelled by iOS")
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
    guard backgroundSync.enabled else { return }
    generation &+= 1
    batch.reset(id)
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
    if userStarted, registered, continued == nil, syncRequest != .submitted {
      syncRequest = .pending
      submitIfActive()
    }
  }

  override func applicationDidBecomeActive(_ application: UIApplication) {
    UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [TransactionAlerts.identifier])
    privacyCover?.removeFromSuperview()
    privacyCover = nil
    super.applicationDidBecomeActive(application)
    submitIfActive()
    checkProgress()
  }

  private func submitIfActive() {
    #if compiler(>=6.2)
    if #available(iOS 26.0, *), syncRequest == .pending, registered, continued == nil,
       UIApplication.shared.applicationState == .active {
      let request = BGContinuedProcessingTaskRequest(identifier: syncID,
        title: SyncDisplay.title, subtitle: SyncDisplay().subtitle)
      request.strategy = .queue
      do {
        try BGTaskScheduler.shared.submit(request)
        syncRequest = .submitted
      } catch {
        // If the system declines, allow the ordinary bounded background window.
        NSLog("Wallet background sync submission failed (%ld)", (error as NSError).code)
        syncRequest = .failed
      }
    }
    #endif
  }

  private func checkProgress() {
    guard !checking, !syncing.isEmpty else { return }
    checking = true
    let ids = syncing
    let session = generation
    let previous = batch
    walletQueue.async { [weak self] in
      guard let self else { return }
      var next = previous
      next.poll(ids) { id, method in
        let request = #"{"version":1,"id":"ios-sync","method":"\#(method)","params":{"walletId":\#(id)}}"#
        guard let raw = self.service?.call(request),
              let response = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any]
        else { return nil }
        return response["result"] as? [String: Any]
      }
      let snapshot = next
      DispatchQueue.main.async {
        self.checking = false
        guard self.generation == session, ids == self.syncing else { return }
        self.batch = snapshot
        self.syncing.subtract(snapshot.finished)
        #if compiler(>=6.2)
        if #available(iOS 26.0, *), let task = self.continued as? BGContinuedProcessingTask {
          task.progress.completedUnitCount = Int64(snapshot.display.completed)
          if task.subtitle != snapshot.display.subtitle {
            task.updateTitle(SyncDisplay.title, subtitle: snapshot.display.subtitle)
          }
        }
        #endif
        if self.syncing.isSubset(of: snapshot.exhausted) {
          if !self.syncing.isEmpty { NSLog("Wallet background sync exhausted retries or stopped") }
          self.finishSync(success: self.syncing.isEmpty)
        }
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
    batch = SyncBatch()
    poll?.invalidate()
    poll = nil
    syncing.removeAll()
    if syncRequest == .submitted {
      BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: syncID)
    }
    syncRequest = .idle
    continued?.expirationHandler = nil
    continued?.setTaskCompleted(success: success)
    continued = nil
    endGrace()
  }

  override func applicationDidEnterBackground(_ application: UIApplication) {
    super.applicationDidEnterBackground(application)
    if backgroundSync.enabled && !syncing.isEmpty && continued == nil && grace == .invalid {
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

// All operations run on the serial wallet queue. The Go wallets receive the
// same high-entropy credential for this installation, never the six digits.
private enum WalletPasscode {
  private struct Record: Codable {
    var key: Data
    var wrappedCredential: Data? = nil
    let verifier: Data
    var failures = 0
    var retryAfter: TimeInterval = 0
    var biometric = false
  }

  // A fresh installation must be able to restore from its recovery phrase
  // even if an old Keychain record outlived the app container.
  private static let service: String = {
    let defaults = UserDefaults.standard
    let name = "walletKeychainInstallation"
    let id = defaults.string(forKey: name) ?? UUID().uuidString
    defaults.set(id, forKey: name)
    return (Bundle.main.bundleIdentifier ?? "cryptopower") + ".wallet-passcode.v1." + id
  }()
  private static func query(_ name: String) -> [String: Any] {
    [kSecClass as String: kSecClassGenericPassword,
     kSecAttrService as String: service,
     kSecAttrAccount as String: name]
  }

  private enum Failure: Error { case unavailable }

  private static func read(_ name: String, biometric: Bool = false) throws -> Data? {
    var attrs = query(name)
    attrs[kSecReturnData as String] = true
    if biometric {
      let context = LAContext()
      context.localizedFallbackTitle = ""
      context.localizedReason = "Unlock your wallet"
      attrs[kSecUseAuthenticationContext as String] = context
    }
    var data: CFTypeRef?
    let status = SecItemCopyMatching(attrs as CFDictionary, &data)
    if status == errSecItemNotFound { return nil }
    guard status == errSecSuccess, let value = data as? Data else { throw Failure.unavailable }
    return value
  }

  private static func save(_ record: Record, create: Bool = false) throws {
    let data = try JSONEncoder().encode(record)
    let status: OSStatus
    if create {
      var attrs = query("pin")
      attrs[kSecValueData as String] = data
      attrs[kSecAttrAccessible as String] = kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly
      status = SecItemAdd(attrs as CFDictionary, nil)
    } else {
      status = SecItemUpdate(query("pin") as CFDictionary, [kSecValueData as String: data] as CFDictionary)
    }
    guard status == errSecSuccess else { throw Failure.unavailable }
  }

  private static func credential(_ pin: String, _ key: Data) -> Data {
    Data(HMAC<SHA256>.authenticationCode(for: Data(pin.utf8), using: SymmetricKey(data: key)))
  }

  private static func verifier(_ value: Data) -> Data {
    Data(HMAC<SHA256>.authenticationCode(for: Data("verify".utf8), using: SymmetricKey(data: value)))
  }

  private static func matches(_ value: Data, _ record: Record) -> Bool {
    HMAC<SHA256>.isValidAuthenticationCode(record.verifier, authenticating: Data("verify".utf8),
                                          using: SymmetricKey(data: value))
  }

  private static func biometricName() -> String? {
    let context = LAContext()
    guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else { return nil }
    switch context.biometryType {
    case .faceID: return "Face ID"
    case .touchID: return "Touch ID"
    default: return nil
    }
  }

  // Existing records derive the wallet credential directly. On PIN rotation,
  // wrap that same credential so every wallet remains accessible.
  private static func unlock(_ pin: String, _ record: Record) throws -> Data? {
    let derived = credential(pin, record.key)
    guard let wrapped = record.wrappedCredential else { return derived }
    let box = try AES.GCM.SealedBox(combined: wrapped)
    return try? AES.GCM.open(box, using: SymmetricKey(data: derived))
  }

  static func handle(_ call: FlutterMethodCall) -> Any {
    func error(_ message: String) -> FlutterError {
      FlutterError(code: "passcode", message: message, details: nil)
    }
    do {
      let stored = try read("pin").map { try JSONDecoder().decode(Record.self, from: $0) }
      if call.method == "passcode.status" {
        let name = biometricName()
        return ["configured": stored != nil, "faceAvailable": name != nil,
                "biometricName": name ?? "", "biometricEnabled": stored?.biometric == true,
                "face": stored?.biometric == true && name != nil] as [String: Any]
      }
      if call.method == "passcode.create" || call.method == "passcode.unlock" {
        guard let pin = call.arguments as? String, pin.utf8.count == 6,
              pin.utf8.allSatisfy({ (48...57).contains($0) }) else { return error("Enter six digits.") }
        if call.method == "passcode.create" {
          guard stored == nil else { return error("A wallet passcode already exists.") }
          let key = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
          let value = credential(pin, key)
          try save(Record(key: key, verifier: verifier(value)), create: true)
          return value.base64EncodedString()
        }
        guard var record = stored else { throw Failure.unavailable }
        let now = Date().timeIntervalSince1970
        if record.retryAfter > now {
          return error("Try again in \(Int(ceil(record.retryAfter - now))) seconds.")
        }
        guard let value = try unlock(pin, record), matches(value, record) else {
          record.failures = min(record.failures + 1, 13)
          if record.failures >= 5 {
            record.retryAfter = now + min(3600, 15 * pow(2.0, Double(record.failures - 5)))
          }
          try save(record)
          return error("Incorrect passcode. Try again.")
        }
        record.failures = 0
        record.retryAfter = 0
        try save(record)
        return value.base64EncodedString()
      }
      guard var record = stored else { throw Failure.unavailable }
      if call.method == "passcode.change" {
        guard let args = call.arguments as? [String: String],
              let pin = args["pin"], pin.utf8.count == 6,
              pin.utf8.allSatisfy({ (48...57).contains($0) }),
              let text = args["credential"], let value = Data(base64Encoded: text),
              matches(value, record) else { throw Failure.unavailable }
        record.key = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        let key = SymmetricKey(data: credential(pin, record.key))
        record.wrappedCredential = try AES.GCM.seal(value, using: key).combined
        guard record.wrappedCredential != nil, try unlock(pin, record) == value else { throw Failure.unavailable }
        try save(record)
        return value.base64EncodedString()
      }
      if call.method == "passcode.disableFace" {
        guard let text = call.arguments as? String, let value = Data(base64Encoded: text),
              matches(value, record) else { throw Failure.unavailable }
        let status = SecItemDelete(query("face") as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure.unavailable }
        record.biometric = false
        try save(record)
        return true
      }
      guard biometricName() != nil else { throw Failure.unavailable }
      if call.method == "passcode.enableFace" {
        guard let text = call.arguments as? String, let value = Data(base64Encoded: text),
              matches(value, record),
              let access = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly,
                                                           .biometryCurrentSet, nil) else { throw Failure.unavailable }
        var attrs = query("face")
        SecItemDelete(attrs as CFDictionary)
        attrs[kSecAttrAccessControl as String] = access
        attrs[kSecValueData as String] = value
        guard SecItemAdd(attrs as CFDictionary, nil) == errSecSuccess else { throw Failure.unavailable }
        do {
          guard let check = try read("face", biometric: true), matches(check, record) else { throw Failure.unavailable }
          record.biometric = true
          try save(record)
          return true
        } catch {
          SecItemDelete(query("face") as CFDictionary)
          throw Failure.unavailable
        }
      }
      if call.method == "passcode.face", record.biometric,
         let value = try read("face", biometric: true), matches(value, record) {
        return value.base64EncodedString()
      }
      throw Failure.unavailable
    } catch {
      return FlutterError(code: "passcode", message: call.method.contains("Face") || call.method == "passcode.face"
        ? "Biometrics unavailable. Use your wallet passcode."
        : "Wallet key unavailable. Check your iPhone passcode settings.", details: nil)
    }
  }
}
