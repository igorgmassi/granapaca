import Flutter
import UIKit
import UserNotifications

final class NativeLocalNotificationsPlugin: NSObject, UNUserNotificationCenterDelegate {
  static let channelName = "io.github.igorgmassi.granapaca/local_notifications"
  private static let identifierPrefix = "granapaca.rem."

  private let channel: FlutterMethodChannel
  private let center: UNUserNotificationCenter
  private let stateLock = NSLock()
  private var destroyed = false
  private var ownsDelegate = false

  init(messenger: FlutterBinaryMessenger) {
    self.channel = FlutterMethodChannel(name: Self.channelName, binaryMessenger: messenger)
    self.center = UNUserNotificationCenter.current()
    super.init()
    if center.delegate == nil {
      center.delegate = self
      ownsDelegate = true
    }
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
  }

  deinit {
    stateLock.lock()
    destroyed = true
    let shouldClearDelegate = ownsDelegate
    ownsDelegate = false
    stateLock.unlock()
    if shouldClearDelegate && center.delegate === self {
      center.delegate = nil
    }
    channel.setMethodCallHandler(nil)
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    if notification.request.identifier.hasPrefix(Self.identifierPrefix) {
      completionHandler([.banner, .sound])
    } else {
      completionHandler([])
    }
  }

  private func isDestroyed() -> Bool {
    stateLock.lock()
    defer { stateLock.unlock() }
    return destroyed
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "isSupported":
      result(true)
    case "getPermissionStatus":
      getPermissionStatus(result: result)
    case "requestPermission":
      requestPermission(result: result)
    case "schedule":
      schedule(arguments: call.arguments as? [String: Any], result: result)
    case "cancel":
      let args = call.arguments as? [String: Any]
      if let id = (args?["id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
        !id.isEmpty
      {
        let requestId = Self.identifierPrefix + id
        center.removePendingNotificationRequests(withIdentifiers: [requestId])
        center.removeDeliveredNotifications(withIdentifiers: [requestId])
      }
      result(nil)
    case "cancelAll":
      cancelAll(result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func getPermissionStatus(result: @escaping FlutterResult) {
    guard !isDestroyed() else {
      Self.deliver(result, value: "unavailable")
      return
    }
    center.getNotificationSettings { [weak self] settings in
      guard let self = self, !self.isDestroyed() else {
        Self.deliver(result, value: "unavailable")
        return
      }
      Self.deliver(result, value: Self.mapAuthorizationStatus(settings.authorizationStatus))
    }
  }

  private func requestPermission(result: @escaping FlutterResult) {
    guard !isDestroyed() else {
      Self.deliver(result, value: "unavailable")
      return
    }
    center.requestAuthorization(options: [.alert, .sound, .badge]) { [weak self] granted, error in
      guard let self = self, !self.isDestroyed() else {
        Self.deliver(result, value: "unavailable")
        return
      }
      if error != nil {
        Self.deliver(result, value: "unavailable")
        return
      }
      Self.deliver(result, value: granted ? "granted" : "denied")
    }
  }

  private func schedule(arguments: [String: Any]?, result: @escaping FlutterResult) {
    guard !isDestroyed() else {
      Self.deliver(result, value: "cancelled")
      return
    }
    guard
      let id = (arguments?["id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
      !id.isEmpty,
      let title = (arguments?["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
      !title.isEmpty,
      let body = (arguments?["body"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
      !body.isEmpty
    else {
      Self.deliver(result, value: "failed")
      return
    }

    let triggerEpochMs = (arguments?["triggerAtEpochMs"] as? NSNumber)?.doubleValue
    center.getNotificationSettings { [weak self] settings in
      guard let self = self, !self.isDestroyed() else {
        Self.deliver(result, value: "cancelled")
        return
      }
      let status = Self.mapAuthorizationStatus(settings.authorizationStatus)
      guard status == "granted" else {
        Self.deliver(result, value: status == "unavailable" ? "unavailable" : "denied")
        return
      }

      let content = UNMutableNotificationContent()
      content.title = title
      content.body = body
      content.sound = .default
      content.threadIdentifier = "granapaca.local_reminders"

      let interval: TimeInterval
      if let triggerEpochMs = triggerEpochMs {
        let targetDate = Date(timeIntervalSince1970: triggerEpochMs / 1000.0)
        interval = max(1.0, targetDate.timeIntervalSinceNow)
      } else {
        interval = 1.0
      }

      let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
      let request = UNNotificationRequest(
        identifier: Self.identifierPrefix + id,
        content: content,
        trigger: trigger
      )
      self.center.add(request) { [weak self] error in
        guard let self = self, !self.isDestroyed() else {
          Self.deliver(result, value: "cancelled")
          return
        }
        Self.deliver(result, value: error == nil ? "scheduled" : "failed")
      }
    }
  }

  private func cancelAll(result: @escaping FlutterResult) {
    let group = DispatchGroup()
    group.enter()
    center.getPendingNotificationRequests { [weak self] requests in
      let ids = requests.map(\.identifier).filter { $0.hasPrefix(Self.identifierPrefix) }
      if !ids.isEmpty {
        self?.center.removePendingNotificationRequests(withIdentifiers: ids)
      }
      group.leave()
    }
    group.enter()
    center.getDeliveredNotifications { [weak self] notifications in
      let ids = notifications
        .map(\.request.identifier)
        .filter { $0.hasPrefix(Self.identifierPrefix) }
      if !ids.isEmpty {
        self?.center.removeDeliveredNotifications(withIdentifiers: ids)
      }
      group.leave()
    }
    group.notify(queue: .main) {
      result(nil)
    }
  }

  private static func deliver(_ result: @escaping FlutterResult, value: String) {
    if Thread.isMainThread {
      result(value)
    } else {
      DispatchQueue.main.async {
        result(value)
      }
    }
  }

  private static func mapAuthorizationStatus(_ status: UNAuthorizationStatus) -> String {
    switch status {
    case .authorized, .provisional, .ephemeral:
      return "granted"
    case .denied:
      return "denied"
    case .notDetermined:
      return "not_determined"
    @unknown default:
      return "unavailable"
    }
  }
}
