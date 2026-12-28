import Flutter
import UIKit
import UniformTypeIdentifiers

final class NativeFileTransferPlugin: NSObject, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
  static let channelName = "io.github.igorgmassi.granapaca/file_transfer"
  private static let defaultMaxBytes = 25 * 1024 * 1024
  private static let exportDirPrefix = "granapaca-export-"

  private enum Mode {
    case pick
    case save
  }

  private let channel: FlutterMethodChannel
  private var currentRequestId: UInt64 = 0
  private var pendingResult: FlutterResult?
  private var pendingMode: Mode?
  private var pendingMaxBytes: Int = NativeFileTransferPlugin.defaultMaxBytes
  private var pendingSaveName: String = "granapaca-arquivo"
  private var activeTempDir: URL?
  private weak var activePicker: UIDocumentPickerViewController?

  init(messenger: FlutterBinaryMessenger) {
    self.channel = FlutterMethodChannel(name: Self.channelName, binaryMessenger: messenger)
    super.init()
    Self.purgeStaleExportDirectories()
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
  }

  deinit {
    cleanupTempDirectory()
    let picker = activePicker
    let result = pendingResult
    activePicker = nil
    pendingResult = nil
    channel.setMethodCallHandler(nil)
    if let picker = picker {
      if Thread.isMainThread {
        picker.delegate = nil
        if picker.presentingViewController != nil && !picker.isBeingDismissed {
          picker.dismiss(animated: false)
        }
      } else {
        DispatchQueue.main.async {
          picker.delegate = nil
          if picker.presentingViewController != nil && !picker.isBeingDismissed {
            picker.dismiss(animated: false)
          }
        }
      }
    }
    if let result = result {
      if Thread.isMainThread {
        result(["status": "cancelled"])
      } else {
        DispatchQueue.main.async {
          result(["status": "cancelled"])
        }
      }
    }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "pickFile":
      handlePickFile(call.arguments as? [String: Any], result: result)
    case "saveFile":
      handleSaveFile(call.arguments as? [String: Any], result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func cancelPendingOperation(dismissPicker: Bool = true) {
    currentRequestId &+= 1
    let result = pendingResult
    pendingResult = nil
    pendingMode = nil
    let picker = activePicker
    activePicker = nil
    cleanupTempDirectory()
    picker?.delegate = nil
    if dismissPicker, let picker = picker, picker.presentingViewController != nil && !picker.isBeingDismissed {
      picker.dismiss(animated: false)
    }
    result?(["status": "cancelled"])
  }

  private func handlePickFile(_ args: [String: Any]?, result: @escaping FlutterResult) {
    let previousPicker = activePicker
    if pendingResult != nil || previousPicker != nil {
      cancelPendingOperation(dismissPicker: false)
    }

    let rawExtensions = (args?["allowedExtensions"] as? [String]) ?? []
    let rawMax = (args?["maxBytes"] as? NSNumber)?.intValue ?? Self.defaultMaxBytes
    let maxBytes = rawMax > 0 ? rawMax : Self.defaultMaxBytes
    let contentTypes = resolveContentTypes(from: rawExtensions)

    currentRequestId &+= 1
    let requestId = currentRequestId
    pendingResult = result
    pendingMode = .pick
    pendingMaxBytes = maxBytes

    let picker = UIDocumentPickerViewController(forOpeningContentTypes: contentTypes, asCopy: true)
    picker.delegate = self
    picker.allowsMultipleSelection = false
    picker.presentationController?.delegate = self
    presentPickerAfterDismissIfNeeded(requestId: requestId, picker: picker, dismissing: previousPicker)
  }

  private func handleSaveFile(_ args: [String: Any]?, result: @escaping FlutterResult) {
    let previousPicker = activePicker
    if pendingResult != nil || previousPicker != nil {
      cancelPendingOperation(dismissPicker: false)
    }

    let rawName = (args?["fileName"] as? String) ?? "granapaca-arquivo"
    let safeName = sanitizeLeafName(rawName)
    guard let typedData = args?["bytes"] as? FlutterStandardTypedData, !typedData.data.isEmpty else {
      result([
        "status": "error",
        "message": "Não há conteúdo para salvar no arquivo.",
      ])
      return
    }

    let tempDir = FileManager.default.temporaryDirectory
      .appendingPathComponent("\(Self.exportDirPrefix)\(UUID().uuidString)", isDirectory: true)
    let tempFileURL = tempDir.appendingPathComponent(safeName, isDirectory: false)
    do {
      try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
      try typedData.data.write(to: tempFileURL, options: [.atomic, .completeFileProtection])
    } catch {
      try? FileManager.default.removeItem(at: tempDir)
      result([
        "status": "error",
        "message": "Não foi possível preparar o arquivo para exportação.",
      ])
      return
    }

    currentRequestId &+= 1
    let requestId = currentRequestId
    pendingResult = result
    pendingMode = .save
    pendingSaveName = safeName
    activeTempDir = tempDir

    let picker = UIDocumentPickerViewController(forExporting: [tempFileURL], asCopy: true)
    picker.delegate = self
    picker.presentationController?.delegate = self
    presentPickerAfterDismissIfNeeded(requestId: requestId, picker: picker, dismissing: previousPicker)
  }

  private func presentPickerAfterDismissIfNeeded(
    requestId: UInt64,
    picker: UIDocumentPickerViewController,
    dismissing: UIViewController?
  ) {
    if let dismissing = dismissing, dismissing.presentingViewController != nil {
      if dismissing.isBeingDismissed {
        if let coordinator = dismissing.transitionCoordinator {
          coordinator.animate(alongsideTransition: nil) { [weak self] _ in
            self?.presentPicker(requestId: requestId, picker: picker)
          }
        } else {
          DispatchQueue.main.async { [weak self] in
            self?.presentPicker(requestId: requestId, picker: picker)
          }
        }
        return
      }
      dismissing.dismiss(animated: false) { [weak self] in
        self?.presentPicker(requestId: requestId, picker: picker)
      }
      return
    }
    presentPicker(requestId: requestId, picker: picker)
  }

  private func presentPicker(requestId: UInt64, picker: UIDocumentPickerViewController) {
    guard currentRequestId == requestId, pendingResult != nil else { return }
    let failureStatus: String = pendingMode == .save ? "save_unavailable" : "picker_unavailable"
    guard let presenter = NfceQrScannerPlugin.topViewController() else {
      finish(requestId: requestId, with: [
        "status": failureStatus,
        "message": "Não foi possível abrir o seletor de arquivos nesta tela.",
      ])
      return
    }
    activePicker = picker
    presenter.present(picker, animated: true)
  }

  func documentPicker(
    _ controller: UIDocumentPickerViewController,
    didPickDocumentsAt urls: [URL]
  ) {
    guard controller === activePicker else { return }
    let requestId = currentRequestId
    let mode = pendingMode
    let maxBytes = pendingMaxBytes
    let fallbackName = pendingSaveName

    activePicker = nil
    controller.delegate = nil

    guard let url = urls.first else {
      finish(requestId: requestId, with: ["status": "cancelled"])
      return
    }

    if mode == .save {
      let savedName = sanitizeLeafName(url.lastPathComponent.isEmpty ? fallbackName : url.lastPathComponent)
      finish(requestId: requestId, with: [
        "status": "saved",
        "fileName": savedName,
      ])
      return
    }

    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      guard let self = self else { return }
      let accessGranted = url.startAccessingSecurityScopedResource()
      defer {
        if accessGranted {
          url.stopAccessingSecurityScopedResource()
        }
        Self.removeTemporaryCopyIfApplicable(url)
      }

      do {
        let values = try url.resourceValues(forKeys: [.fileSizeKey, .contentTypeKey])
        if let size = values.fileSize, size > maxBytes {
          DispatchQueue.main.async {
            self.finish(requestId: requestId, with: [
              "status": "file_too_large",
              "size": size,
            ])
          }
          return
        }

        let (data, exceededLimit, totalRead) = try Self.readBoundedData(from: url, maxBytes: maxBytes)
        if exceededLimit {
          DispatchQueue.main.async {
            self.finish(requestId: requestId, with: [
              "status": "file_too_large",
              "size": totalRead,
            ])
          }
          return
        }

        let fileName = self.sanitizeLeafName(url.lastPathComponent.isEmpty ? "arquivo" : url.lastPathComponent)
        let mimeType = values.contentType?.preferredMIMEType
        let payloadData = FlutterStandardTypedData(bytes: data)
        var payload: [String: Any] = [
          "status": "picked",
          "fileName": fileName,
          "bytes": payloadData,
        ]
        if let mimeType = mimeType, !mimeType.isEmpty {
          payload["mimeType"] = mimeType
        }
        DispatchQueue.main.async {
          self.finish(requestId: requestId, with: payload)
        }
      } catch let error as NSError {
        let isPermissionDenied =
          (error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoPermissionError) ||
          (error.domain == NSPOSIXErrorDomain && (error.code == Int(EACCES) || error.code == Int(EPERM)))
        let isNotFound =
          (error.domain == NSCocoaErrorDomain &&
            (error.code == NSFileReadNoSuchFileError || error.code == NSFileNoSuchFileError)) ||
          (error.domain == NSPOSIXErrorDomain && error.code == Int(ENOENT))
        let payload: [String: Any]
        if isPermissionDenied {
          payload = [
            "status": "permission_denied",
            "message": "Permissão negada para ler o arquivo selecionado.",
          ]
        } else if isNotFound {
          payload = [
            "status": "file_not_found",
            "message": "O arquivo selecionado não foi encontrado.",
          ]
        } else {
          payload = [
            "status": "error",
            "message": "Não foi possível ler o arquivo selecionado. Tente novamente.",
          ]
        }
        DispatchQueue.main.async {
          self.finish(requestId: requestId, with: payload)
        }
      }
    }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    guard controller === activePicker else { return }
    finish(requestId: currentRequestId, with: ["status": "cancelled"])
  }

  func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
    guard presentationController.presentedViewController === activePicker else { return }
    finish(requestId: currentRequestId, with: ["status": "cancelled"])
  }

  private func finish(requestId: UInt64, with payload: [String: Any]) {
    guard currentRequestId == requestId else { return }
    currentRequestId &+= 1
    let result = pendingResult
    pendingResult = nil
    pendingMode = nil
    let picker = activePicker
    activePicker = nil
    picker?.delegate = nil
    cleanupTempDirectory()
    result?(payload)
  }

  private func cleanupTempDirectory() {
    guard let tempDir = activeTempDir else { return }
    activeTempDir = nil
    try? FileManager.default.removeItem(at: tempDir)
  }

  private static func readBoundedData(from url: URL, maxBytes: Int) throws -> (Data, Bool, Int) {
    guard let stream = InputStream(url: url) else {
      throw NSError(domain: NSCocoaErrorDomain, code: NSFileReadNoSuchFileError)
    }
    stream.open()
    defer { stream.close() }
    if stream.streamStatus == .error {
      throw stream.streamError ?? NSError(domain: NSCocoaErrorDomain, code: NSFileReadUnknownError)
    }

    let chunkSize = 8192
    let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: chunkSize)
    defer { buffer.deallocate() }

    var data = Data()
    while stream.hasBytesAvailable {
      let read = stream.read(buffer, maxLength: chunkSize)
      if read < 0 {
        throw stream.streamError ?? NSError(domain: NSCocoaErrorDomain, code: NSFileReadUnknownError)
      }
      if read == 0 {
        break
      }
      let nextCount = data.count + read
      if nextCount > maxBytes {
        return (Data(), true, nextCount)
      }
      data.append(buffer, count: read)
    }
    if stream.streamStatus == .error {
      throw stream.streamError ?? NSError(domain: NSCocoaErrorDomain, code: NSFileReadUnknownError)
    }
    return (data, false, data.count)
  }

  private static func removeTemporaryCopyIfApplicable(_ url: URL) {
    let canonicalTarget = url.resolvingSymlinksInPath().standardizedFileURL.path
    var canonicalTemp = FileManager.default.temporaryDirectory
      .resolvingSymlinksInPath()
      .standardizedFileURL
      .path
    if !canonicalTemp.hasSuffix("/") {
      canonicalTemp.append("/")
    }
    if canonicalTarget.hasPrefix(canonicalTemp) {
      try? FileManager.default.removeItem(at: url)
    }
  }

  private static func purgeStaleExportDirectories() {
    let fileManager = FileManager.default
    let tempDir = fileManager.temporaryDirectory
    guard let entries = try? fileManager.contentsOfDirectory(
      at: tempDir,
      includingPropertiesForKeys: nil,
      options: [.skipsHiddenFiles]
    ) else {
      return
    }
    for entry in entries where entry.lastPathComponent.hasPrefix(exportDirPrefix) {
      try? fileManager.removeItem(at: entry)
    }
  }

  private func resolveContentTypes(from extensions: [String]) -> [UTType] {
    var types: [UTType] = []
    var includeGenericFallback = extensions.isEmpty
    for rawExt in extensions {
      let ext = rawExt.trimmingCharacters(in: .whitespacesAndNewlines)
        .lowercased()
        .trimmingCharacters(in: CharacterSet(charactersIn: "."))
      if ext.isEmpty { continue }
      if ext == "gpaca" || ext == "ofx" {
        includeGenericFallback = true
      }
      if let utType = UTType(filenameExtension: ext), !types.contains(utType) {
        types.append(utType)
      }
    }
    if includeGenericFallback && !types.contains(.data) {
      types.append(.data)
    }
    if types.isEmpty {
      types.append(.item)
    }
    return types
  }

  private func sanitizeLeafName(_ raw: String) -> String {
    let normalized = raw.replacingOccurrences(of: "\\", with: "/")
      .trimmingCharacters(in: .whitespacesAndNewlines)
    let withoutControl = normalized.unicodeScalars
      .filter { $0.value >= 0x20 && $0.value != 0x7F }
      .map(String.init)
      .joined()
    let leaf = (withoutControl as NSString).lastPathComponent
      .trimmingCharacters(in: .whitespacesAndNewlines)
    if leaf.isEmpty || leaf == "." || leaf == ".." || leaf == "/" {
      return "granapaca-arquivo"
    }
    return leaf
  }
}
