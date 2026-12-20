import Flutter
import UIKit
import UserNotifications

private final class OtpNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    if #available(iOS 14.0, *) {
      completionHandler([.banner, .sound])
    } else {
      completionHandler([.alert, .sound])
    }
  }
}

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let notificationDelegate = OtpNotificationDelegate()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let channel = FlutterMethodChannel(
      name: "com.roadpulse.app/notifications",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )

    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "showOtp",
            let args = call.arguments as? [String: Any] else {
        result(FlutterMethodNotImplemented)
        return
      }
      let title = (args["title"] as? String) ?? "Дорожный пульс"
      let body = (args["body"] as? String) ?? ""
      self?.showOtpNotification(title: title, body: body)
      result(nil)
    }
  }

  private func showOtpNotification(title: String, body: String) {
    let center = UNUserNotificationCenter.current()
    if center.delegate == nil {
      center.delegate = notificationDelegate
    }
    center.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in
      let content = UNMutableNotificationContent()
      content.title = title
      content.body = body
      content.sound = .default

      let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 0.1, repeats: false)
      let request = UNNotificationRequest(
        identifier: "road_pulse_otp",
        content: content,
        trigger: trigger
      )
      center.add(request, withCompletionHandler: nil)
    }
  }
}
