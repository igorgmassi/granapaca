import Flutter
import Foundation
import Security

final class NativeKeystorePlugin: NSObject {
  static let channelName = "io.github.igorgmassi.granapaca/secure_keystore"
  private static let serviceName = "io.github.igorgmassi.granapaca.keystore"

  private let channel: FlutterMethodChannel

  init(messenger: FlutterBinaryMessenger) {
    self.channel = FlutterMethodChannel(name: Self.channelName, binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
  }

  deinit {
    channel.setMethodCallHandler(nil)
  }

  private func sanitizeKey(_ rawKey: String?) -> String? {
    guard let trimmed = rawKey?.trimmingCharacters(in: .whitespacesAndNewlines),
      !trimmed.isEmpty
    else {
      return nil
    }
    let allowed = CharacterSet(
      charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-"
    )
    let scalars = trimmed.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }
    return String(scalars)
  }

  private func baseQuery(account: String) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: Self.serviceName,
      kSecAttrAccount as String: account,
    ]
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "read":
      handleRead(call, result: result)
    case "write":
      handleWrite(call, result: result)
    case "delete":
      handleDelete(call, result: result)
    case "deleteAll":
      handleDeleteAll(result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func handleRead(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any]
    guard let key = sanitizeKey(args?["key"] as? String) else {
      result(
        FlutterError(
          code: "KEYSTORE_INVALID_KEY",
          message: "Chave inválida.",
          details: nil
        )
      )
      return
    }
    var query = baseQuery(account: key)
    query[kSecReturnData as String] = true
    query[kSecMatchLimit as String] = kSecMatchLimitOne

    var item: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &item)
    if status == errSecItemNotFound {
      result(nil)
      return
    }
    guard status == errSecSuccess, let data = item as? Data else {
      result(
        FlutterError(
          code: "KEYSTORE_READ_FAILED",
          message: "Não foi possível ler a chave no Keychain do sistema.",
          details: nil
        )
      )
      return
    }
    result(FlutterStandardTypedData(bytes: data))
  }

  private func handleWrite(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any]
    guard let key = sanitizeKey(args?["key"] as? String),
      let typedData = args?["value"] as? FlutterStandardTypedData
    else {
      result(
        FlutterError(
          code: "KEYSTORE_INVALID_ARG",
          message: "Argumentos inválidos.",
          details: nil
        )
      )
      return
    }
    let data = typedData.data
    let query = baseQuery(account: key)
    let attributes: [String: Any] = [
      kSecValueData as String: data,
      kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
    ]
    let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
    if updateStatus == errSecSuccess {
      result(nil)
      return
    }
    if updateStatus != errSecItemNotFound {
      result(
        FlutterError(
          code: "KEYSTORE_WRITE_FAILED",
          message: "Não foi possível atualizar a chave no Keychain do sistema.",
          details: nil
        )
      )
      return
    }

    var addQuery = query
    addQuery[kSecValueData as String] = data
    addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
    if addStatus == errSecSuccess {
      result(nil)
      return
    }
    result(
      FlutterError(
        code: "KEYSTORE_WRITE_FAILED",
        message: "Não foi possível gravar a chave no Keychain do sistema.",
        details: nil
      )
    )
  }

  private func handleDelete(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any]
    guard let key = sanitizeKey(args?["key"] as? String) else {
      result(
        FlutterError(
          code: "KEYSTORE_INVALID_KEY",
          message: "Chave inválida.",
          details: nil
        )
      )
      return
    }
    let status = SecItemDelete(baseQuery(account: key) as CFDictionary)
    if status == errSecSuccess || status == errSecItemNotFound {
      result(nil)
      return
    }
    result(
      FlutterError(
        code: "KEYSTORE_DELETE_FAILED",
        message: "Não foi possível remover a chave no Keychain do sistema.",
        details: nil
      )
    )
  }

  private func handleDeleteAll(result: @escaping FlutterResult) {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: Self.serviceName,
    ]
    let status = SecItemDelete(query as CFDictionary)
    if status == errSecSuccess || status == errSecItemNotFound {
      result(nil)
      return
    }
    result(
      FlutterError(
        code: "KEYSTORE_DELETE_FAILED",
        message: "Não foi possível limpar o Keychain do sistema.",
        details: nil
      )
    )
  }
}
