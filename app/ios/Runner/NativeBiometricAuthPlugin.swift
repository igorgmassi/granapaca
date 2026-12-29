import Flutter
import LocalAuthentication
import UIKit

final class NativeBiometricAuthPlugin: NSObject {
  static let channelName = "io.github.igorgmassi.granapaca/biometric_auth"

  private let channel: FlutterMethodChannel
  private let stateLock = NSLock()
  private var destroyed = false
  private var currentSessionId: UInt64 = 0
  private var pendingResult: FlutterResult?
  private var activeContext: LAContext?

  init(messenger: FlutterBinaryMessenger) {
    self.channel = FlutterMethodChannel(name: Self.channelName, binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
  }

  deinit {
    stateLock.lock()
    destroyed = true
    stateLock.unlock()
    cancelActiveAuthentication()
    channel.setMethodCallHandler(nil)
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "isAvailable":
      result(isBiometricAvailable())
    case "authenticate":
      let args = call.arguments as? [String: Any]
      let reason = (args?["localizedReason"] as? String)?
        .trimmingCharacters(in: .whitespacesAndNewlines)
      let fallbackTitle = (args?["negativeButtonText"] as? String)?
        .trimmingCharacters(in: .whitespacesAndNewlines)
      authenticate(
        reason: (reason?.isEmpty == false)
          ? reason!
          : "Desbloqueie o GranaPaCá para acessar suas finanças",
        fallbackTitle: (fallbackTitle?.isEmpty == false) ? fallbackTitle! : "Usar PIN",
        result: result
      )
    case "cancelAuthenticate":
      cancelActiveAuthentication()
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func isBiometricAvailable() -> Bool {
    stateLock.lock()
    let isDestroyed = destroyed
    stateLock.unlock()
    if isDestroyed {
      return false
    }
    let context = LAContext()
    var error: NSError?
    return context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
  }

  private func authenticate(
    reason: String,
    fallbackTitle: String,
    result: @escaping FlutterResult
  ) {
    cancelActiveAuthentication()

    stateLock.lock()
    let isDestroyed = destroyed
    stateLock.unlock()
    if isDestroyed {
      deliver(result, status: "cancelled")
      return
    }

    let context = LAContext()
    context.localizedFallbackTitle = fallbackTitle
    context.localizedCancelTitle = "Cancelar"

    var authError: NSError?
    guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &authError) else {
      deliver(result, status: "unavailable")
      return
    }

    stateLock.lock()
    if destroyed {
      stateLock.unlock()
      context.invalidate()
      deliver(result, status: "cancelled")
      return
    }
    currentSessionId &+= 1
    let sessionId = currentSessionId
    pendingResult = result
    activeContext = context
    stateLock.unlock()

    context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: reason) {
      [weak self] success, error in
      guard let self = self else { return }
      if success {
        self.finish(sessionId: sessionId, status: "authenticated")
      } else {
        self.finish(sessionId: sessionId, status: Self.mapError(error))
      }
    }
  }

  private func cancelActiveAuthentication() {
    stateLock.lock()
    currentSessionId &+= 1
    let result = pendingResult
    pendingResult = nil
    let context = activeContext
    activeContext = nil
    stateLock.unlock()

    context?.invalidate()
    if let result = result {
      deliver(result, status: "cancelled")
    }
  }

  private func finish(sessionId: UInt64, status: String) {
    stateLock.lock()
    guard currentSessionId == sessionId, let result = pendingResult else {
      stateLock.unlock()
      return
    }
    pendingResult = nil
    let context = activeContext
    activeContext = nil
    stateLock.unlock()

    context?.invalidate()
    deliver(result, status: status)
  }

  private func deliver(_ result: @escaping FlutterResult, status: String) {
    if Thread.isMainThread {
      result(status)
    } else {
      DispatchQueue.main.async {
        result(status)
      }
    }
  }

  private static func mapError(_ error: Error?) -> String {
    guard let laError = error as? LAError else {
      return "failed"
    }
    switch laError.code {
    case .userCancel, .appCancel, .systemCancel, .userFallback:
      return "cancelled"
    case .biometryNotAvailable, .biometryNotEnrolled, .passcodeNotSet:
      return "unavailable"
    case .authenticationFailed, .biometryLockout, .invalidContext, .notInteractive:
      return "failed"
    @unknown default:
      return "failed"
    }
  }
}
