import Flutter
import UIKit
import NetworkExtension

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    registerWifiJoinChannel(with: engineBridge.pluginRegistry)
  }

  // ── Wi-Fi Join Channel（步驟十新增） ─────────────────────────────
  //
  // 使用 NEHotspotConfigurationManager，joinOnce = false。
  // 需要 Runner.entitlements 開啟
  //   com.apple.developer.networking.HotspotConfiguration。
  // 需要 Info.plist 包含 NSLocalNetworkUsageDescription
  //   （iOS 14+ Local Network Privacy）。
  //
  // 回傳碼與 Dart 端 wifiJoinResultFromCode 對應：
  //   success / alreadyConnected / userDenied /
  //   invalidCredentials / unknown
  private func registerWifiJoinChannel(with registry: FlutterPluginRegistry) {
    guard let registrar = registry.registrar(forPlugin: "WifiJoinChannel") else {
      return
    }
    let channel = FlutterMethodChannel(
      name: "com.ck01app.wifisharehub/wifi_join",
      binaryMessenger: registrar.messenger()
    )
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "join":
        let args = call.arguments as? [String: Any]
        let ssid = args?["ssid"] as? String ?? ""
        let password = args?["password"] as? String ?? ""
        if ssid.isEmpty {
          result(FlutterError(code: "unknown", message: "ssid is required", details: nil))
          return
        }
        Self.joinWifi(ssid: ssid, password: password, result: result)
      case "forget":
        let args = call.arguments as? [String: Any]
        let ssid = args?["ssid"] as? String ?? ""
        if ssid.isEmpty {
          result(nil)
          return
        }
        NEHotspotConfigurationManager.shared.removeConfiguration(forSSID: ssid)
        result("success")
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private static func joinWifi(
    ssid: String,
    password: String,
    result: @escaping FlutterResult
  ) {
    let configuration: NEHotspotConfiguration
    if password.isEmpty {
      configuration = NEHotspotConfiguration(ssid: ssid)
    } else {
      configuration = NEHotspotConfiguration(
        ssid: ssid,
        passphrase: password,
        isWEP: false
      )
    }
    // joinOnce = false：保留設定，直到明確呼叫 forget 才移除。
    // 與步驟十二點五 NEPacketTunnelProvider 共存時需要此設定持久化。
    configuration.joinOnce = false

    NEHotspotConfigurationManager.shared.apply(configuration) { error in
      DispatchQueue.main.async {
        if let nsError = error as NSError? {
          if nsError.domain == NEHotspotConfigurationErrorDomain {
            switch nsError.code {
            case NEHotspotConfigurationError.alreadyAssociated.rawValue:
              result("alreadyConnected")
              return
            case NEHotspotConfigurationError.userDenied.rawValue,
                 NEHotspotConfigurationError.applicationIsNotInForeground.rawValue:
              // 使用者拒絕，或 App 不在前景（iOS 要求呼叫時在前景）
              result("userDenied")
              return
            case NEHotspotConfigurationError.invalidWPAPassphrase.rawValue,
                 NEHotspotConfigurationError.invalidWEPPassphrase.rawValue:
              result("invalidCredentials")
              return
            case NEHotspotConfigurationError.invalidSSID.rawValue:
              result("hostNotFound")
              return
            default:
              result("unknown")
              return
            }
          }
          result("unknown")
          return
        }
        result("success")
      }
    }
  }
}