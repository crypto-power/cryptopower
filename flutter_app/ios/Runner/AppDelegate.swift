import Flutter
import Flutterbridge
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  private let walletQueue = DispatchQueue(label: "cryptopower.wallet")
  private var service: FlutterbridgeService?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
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
      return wallet.call(payload)
    case "close":
      service?.close()
      service = nil
      return nil
    default: return FlutterMethodNotImplemented
    }
  }

  override func applicationWillTerminate(_ application: UIApplication) {
    walletQueue.sync { service?.close(); service = nil }
    super.applicationWillTerminate(application)
  }
}
