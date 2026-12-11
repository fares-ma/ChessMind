import AVFoundation
import Flutter
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, AVSpeechSynthesizerDelegate {
  private let tts = AVSpeechSynthesizer()
  private let reminderIdentifier = "chessmind_daily_reminder"
  private let coachAnalysisIdentifier = "chessmind_coach_analysis"

  private var oauthChannel: FlutterMethodChannel?
  private var reminderChannel: FlutterMethodChannel?
  private var ttsChannel: FlutterMethodChannel?
  private var appIconChannel: FlutterMethodChannel?
  private var shareChannel: FlutterMethodChannel?
  private var activeUtteranceId: ObjectIdentifier?
  private var pendingOAuthCallbackUri: String?
  private var pendingNotificationRoute: String?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self
    tts.delegate = self
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func application(
    _ app: UIApplication,
    open url: URL,
    options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    if handleIncomingUrl(url) {
      return true
    }
    return super.application(app, open: url, options: options)
  }

  func handleIncomingUrl(_ url: URL) -> Bool {
    let raw = url.absoluteString
    if raw.lowercased().hasPrefix("chessmind://auth") {
      pendingOAuthCallbackUri = raw
      if let ch = oauthChannel {
        ch.invokeMethod("onCallback", arguments: raw) { [weak self] response in
          if !(response is FlutterError),
             (response as AnyObject?) !== (FlutterMethodNotImplemented as AnyObject) {
            if self?.pendingOAuthCallbackUri == raw {
              self?.pendingOAuthCallbackUri = nil
            }
          }
        }
      }
      return true
    }
    return false
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    if #available(iOS 14.0, *) {
      completionHandler([.banner, .sound, .list])
    } else {
      completionHandler([.alert, .sound])
    }
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    let userInfo = response.notification.request.content.userInfo
    if let route = userInfo["route"] as? String, !route.isEmpty {
      pendingNotificationRoute = route
      if let ch = reminderChannel {
        ch.invokeMethod("onNotificationRoute", arguments: route) { [weak self] response in
          if !(response is FlutterError),
             (response as AnyObject?) !== (FlutterMethodNotImplemented as AnyObject) {
            if self?.pendingNotificationRoute == route {
              self?.pendingNotificationRoute = nil
            }
          }
        }
      }
    }
    completionHandler()
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let messenger = engineBridge.applicationRegistrar.messenger()

    let oauthCh = FlutterMethodChannel(
      name: "com.chessmind.chessmind/oauth",
      binaryMessenger: messenger
    )
    self.oauthChannel = oauthCh
    oauthCh.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      switch call.method {
      case "consumePendingCallback":
        let uri = self.pendingOAuthCallbackUri
        self.pendingOAuthCallbackUri = nil
        result(uri)
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    let channel = FlutterMethodChannel(
      name: "com.chessmind.chessmind/tts",
      binaryMessenger: messenger
    )
    self.ttsChannel = channel

    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "isAvailable":
        result(true)
      case "stop":
        if let self = self {
          self.activeUtteranceId = nil
          _ = self.tts.stopSpeaking(at: .immediate)
          try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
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
        let volume = args["volume"] as? Double ?? 1.0

        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = self.bestVoice(for: lang)
        utterance.rate = self.clampedRate(rate)
        utterance.volume = min(max(Float(volume), 0.0), 1.0)
        self.activeUtteranceId = ObjectIdentifier(utterance)

        _ = self.tts.stopSpeaking(at: .immediate)

        try? AVAudioSession.sharedInstance().setCategory(
          .playback,
          options: [.mixWithOthers]
        )
        try? AVAudioSession.sharedInstance().setActive(true)

        self.tts.speak(utterance)
        result(true)
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    let iconCh = FlutterMethodChannel(
      name: "com.chessmind.chessmind/app_icon",
      binaryMessenger: messenger
    )
    self.appIconChannel = iconCh
    iconCh.setMethodCallHandler { call, result in
      switch call.method {
      case "supportsAlternateIcons":
        result(UIApplication.shared.supportsAlternateIcons)
      case "setAlternateIcon":
        guard UIApplication.shared.supportsAlternateIcons else {
          result(false)
          return
        }
        let args = call.arguments as? [String: Any]
        let iconName = (args?["iconName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let target: String? = (iconName?.isEmpty == false) ? iconName : nil
        if UIApplication.shared.alternateIconName == target {
          result(true)
          return
        }
        UIApplication.shared.setAlternateIconName(target) { error in
          DispatchQueue.main.async {
            result(error == nil)
          }
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    let remCh = FlutterMethodChannel(
      name: "com.chessmind.chessmind/reminder",
      binaryMessenger: messenger
    )
    self.reminderChannel = remCh

    remCh.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(false)
        return
      }
      switch call.method {
      case "consumePendingRoute":
        let route = self.pendingNotificationRoute
        self.pendingNotificationRoute = nil
        result(route)
      case "configureBackgroundSync":
        result(true)
      case "sendCoachAnalysis":
        let args = call.arguments as? [String: Any]
        let title = args?["title"] as? String ?? "ChessMind"
        let body = args?["body"] as? String ?? ""
        let route = args?["route"] as? String ?? "/flashcards"
        self.sendCoachAnalysisNotification(title: title, body: body, route: route, result: result)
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

    let shareCh = FlutterMethodChannel(
      name: "com.chessmind.chessmind/share",
      binaryMessenger: messenger
    )
    self.shareChannel = shareCh
    shareCh.setMethodCallHandler { [weak self] call, result in
      guard call.method == "sharePng" else {
        result(FlutterMethodNotImplemented)
        return
      }
      let args = call.arguments as? [String: Any]
      guard let typedData = args?["bytes"] as? FlutterStandardTypedData,
            !typedData.data.isEmpty,
            let image = UIImage(data: typedData.data) else {
        result(FlutterError(code: "EMPTY_IMAGE", message: "PNG bytes cannot be empty", details: nil))
        return
      }
      let shareText = (args?["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
      var items: [Any] = [image]
      if !shareText.isEmpty {
        items.append(shareText)
      }
      DispatchQueue.main.async {
        guard let root = self?.window?.rootViewController
            ?? UIApplication.shared.connectedScenes
              .compactMap({ $0 as? UIWindowScene })
              .flatMap({ $0.windows })
              .first(where: { $0.isKeyWindow })?
              .rootViewController else {
          result(false)
          return
        }
        var top = root
        while let presented = top.presentedViewController {
          top = presented
        }
        let activity = UIActivityViewController(activityItems: items, applicationActivities: nil)
        if let pop = activity.popoverPresentationController {
          pop.sourceView = top.view
          pop.sourceRect = CGRect(
            x: top.view.bounds.midX,
            y: top.view.bounds.midY,
            width: 1,
            height: 1
          )
          pop.permittedArrowDirections = []
        }
        top.present(activity, animated: true) {
          result(true)
        }
      }
    }
  }

  private func sendCoachAnalysisNotification(
    title: String,
    body: String,
    route: String,
    result: @escaping FlutterResult
  ) {
    let center = UNUserNotificationCenter.current()
    center.requestAuthorization(options: [.alert, .sound, .badge]) { [weak self] granted, _ in
      guard let self = self, granted else {
        DispatchQueue.main.async { result(false) }
        return
      }
      let content = UNMutableNotificationContent()
      content.title = title
      content.body = body
      content.sound = .default
      content.userInfo = ["route": route]

      let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
      let request = UNNotificationRequest(
        identifier: self.coachAnalysisIdentifier,
        content: content,
        trigger: trigger
      )
      center.add(request) { error in
        DispatchQueue.main.async { result(error == nil) }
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
      content.userInfo = ["route": "/puzzles"]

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
      content.userInfo = ["route": "/puzzles"]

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

  private func bestVoice(for lang: String) -> AVSpeechSynthesisVoice? {
    let all = AVSpeechSynthesisVoice.speechVoices()
    let isArabic = lang.lowercased().hasPrefix("ar")
    let prefixes = isArabic ? ["ar-sa", "ar-eg", "ar"] : ["en-us", "en-gb", "en"]
    for prefix in prefixes {
      let matches = all
        .filter { $0.language.lowercased().hasPrefix(prefix) }
        .sorted { $0.quality.rawValue > $1.quality.rawValue }
      if let top = matches.first {
        return top
      }
    }
    return AVSpeechSynthesisVoice(language: isArabic ? "ar-SA" : "en-US")
      ?? AVSpeechSynthesisVoice(language: "en-US")
  }

  func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
    let uttId = ObjectIdentifier(utterance)
    DispatchQueue.main.async { [weak self] in
      guard let self = self, self.activeUtteranceId == uttId else { return }
      self.activeUtteranceId = nil
      try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
      self.ttsChannel?.invokeMethod("onFinished", arguments: nil)
    }
  }

  func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
    let uttId = ObjectIdentifier(utterance)
    DispatchQueue.main.async { [weak self] in
      guard let self = self, self.activeUtteranceId == uttId else { return }
      self.activeUtteranceId = nil
      try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
      self.ttsChannel?.invokeMethod("onFinished", arguments: nil)
    }
  }
}
