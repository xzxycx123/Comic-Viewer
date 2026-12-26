import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let messenger = engineBridge.applicationRegistrar.messenger()
    FlutterMethodChannel(name: "jm_comic/app", binaryMessenger: messenger)
      .setMethodCallHandler { call, result in
        switch call.method {
        case "versionName":
          result(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString"))
        case "isLowEndDevice":
          result(ProcessInfo.processInfo.physicalMemory <= 3 * 1024 * 1024 * 1024)
        case "openUrl":
          guard let args = call.arguments as? [String: Any],
                let value = args["url"] as? String,
                let url = URL(string: value),
                ["https", "http"].contains(url.scheme?.lowercased() ?? ""),
                url.host != nil else {
            result(false)
            return
          }
          UIApplication.shared.open(url, options: [:]) { result($0) }
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    let reader = ComicPDFReader()
    FlutterMethodChannel(name: "jm_comic/pdf_reader", binaryMessenger: messenger)
      .setMethodCallHandler(reader.handle)
  }
}
