import AVFoundation
import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let tts = AVSpeechSynthesizer()
  private let reminderIdentifier = "chessmind_daily_reminder"

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let messenger = engineBridge.applicationRegistrar.messenger()
    let channel = FlutterMethodChannel(
      name: "com.chessmind.chessmind/tts",
      binaryMessenger: messenger
    )

    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "isAvailable":
        result(true)
      case "stop":
        if let self = self {
          _ = self.tts.stopSpeaking(at: .immediate)
        }
        result(true)
      case "speak":
        guard let self = self,
              let args = call.arguments as? [String: Any],
              let text = args["text"] as? String,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
          result(false)
          return
        }
        let lang = args["lang"] as? String ?? "en-US"
        let rate = args["rate"] as? Double ?? 0.96

        _ = self.tts.stopSpeaking(at: .immediate)

        let utterance = AVSpeechUtterance(string: text)
        let voiceLang = lang.lowercased().hasPrefix("ar") ? "ar-SA" : "en-US"
        utterance.voice = AVSpeechSynthesisVoice(language: voiceLang)
          ?? AVSpeechSynthesisVoice(language: "en-US")
        utterance.rate = self.clampedRate(rate)

        try? AVAudioSession.sharedInstance().setCategory(.playback, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)

        self.tts.speak(utterance)
        result(true)
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    let reminderChannel = FlutterMethodChannel(
      name: "com.chessmind.chessmind/reminder",
      binaryMessenger: messenger
    )

    reminderChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(false)
        return
      }
      switch call.method {
      case "scheduleDaily":
        let args = call.arguments as? [String: Any]
        let hour = min(max(args?["hour"] as? Int ?? 20, 0), 23)
        let minute = min(max(args?["minute"] as? Int ?? 0, 0), 59)
        let isArabic = args?["isArabic"] as? Bool ?? true
        self.scheduleDailyReminder(hour: hour, minute: minute, isArabic: isArabic, result: result)
      case "cancelDaily":
        UNUserNotificationCenter.current()
          .removePendingNotificationRequests(withIdentifiers: [self.reminderIdentifier])
        result(true)
      case "sendTest":
        let args = call.arguments as? [String: Any]
        let isArabic = args?["isArabic"] as? Bool ?? true
        self.sendTestReminder(isArabic: isArabic, result: result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func scheduleDailyReminder(
    hour: Int,
    minute: Int,
    isArabic: Bool,
    result: @escaping FlutterResult
  ) {
    let center = UNUserNotificationCenter.current()
    center.requestAuthorization(options: [.alert, .sound, .badge]) { [weak self] granted, _ in
      guard let self = self, granted else {
        DispatchQueue.main.async { result(false) }
        return
      }
      center.removePendingNotificationRequests(withIdentifiers: [self.reminderIdentifier])
      let content = UNMutableNotificationContent()
      content.title = isArabic
        ? "وقت تدريبك الشطرنجي اليوم!"
        : "Time for your daily ChessMind drill!"
      content.body = isArabic
        ? "حافظ على سلسلتك اليومية بألغاز التكتيك ومراجعة الافتتاحيات."
        : "Keep your streak alive with a quick tactics & opening session."
      content.sound = .default

      var dateComponents = DateComponents()
      dateComponents.hour = hour
      dateComponents.minute = minute
      let trigger = UNCalendarNotificationTrigger(dateMatching: dateComponents, repeats: true)
      let request = UNNotificationRequest(
        identifier: self.reminderIdentifier,
        content: content,
        trigger: trigger
      )
      center.add(request) { error in
        DispatchQueue.main.async { result(error == nil) }
      }
    }
  }

  private func sendTestReminder(isArabic: Bool, result: @escaping FlutterResult) {
    let center = UNUserNotificationCenter.current()
    center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
      guard granted else {
        DispatchQueue.main.async { result(false) }
        return
      }
      let content = UNMutableNotificationContent()
      content.title = isArabic
        ? "عقل الشطرنج — تنبيه تجريبي"
        : "ChessMind — Test Reminder"
      content.body = isArabic
        ? "حافظ على سلسلتك اليومية بألغاز التكتيك ومراجعة الافتتاحيات."
        : "Keep your streak alive with a quick tactics & opening session."
      content.sound = .default

      let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
      let request = UNNotificationRequest(
        identifier: "chessmind_test_reminder",
        content: content,
        trigger: trigger
      )
      center.add(request) { error in
        DispatchQueue.main.async { result(error == nil) }
      }
    }
  }

  private func clampedRate(_ r: Double) -> Float {
    return min(max(Float(r * 0.5), 0.25), 0.65)
  }
}
