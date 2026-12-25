import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    if let controller = window?.rootViewController as? FlutterViewController {
      let channel = FlutterMethodChannel(
        name: "dareeba/store", binaryMessenger: controller.binaryMessenger)
      channel.setMethodCallHandler { call, result in
        let defaults = UserDefaults.standard
        if call.method == "load" {
          var all: [String: String] = [:]
          for key in ["dark", "mistakes", "seen", "history", "open", "daily"] {
            if let value = defaults.string(forKey: key) {
              all[key] = value
            }
          }
          result(all)
        } else if call.method == "set",
          let args = call.arguments as? [String: Any],
          let key = args["key"] as? String
        {
          if let value = args["value"] as? String {
            defaults.set(value, forKey: key)
          } else {
            defaults.removeObject(forKey: key)
          }
          result(nil)
        } else {
          result(FlutterMethodNotImplemented)
        }
      }
    }
    GeneratedPluginRegistrant.register(with: self)
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}
