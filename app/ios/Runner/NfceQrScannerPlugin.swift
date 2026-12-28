import AVFoundation
import Flutter
import UIKit

final class NfceQrScannerPlugin: NSObject {
  static let channelName = "io.github.igorgmassi.granapaca/nfce_qr_scanner"

  private let channel: FlutterMethodChannel
  private var pendingResult: FlutterResult?
  private var currentScanId: UInt64 = 0
  private weak var activeController: NfceQrScannerViewController?

  init(messenger: FlutterBinaryMessenger) {
    self.channel = FlutterMethodChannel(name: Self.channelName, binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
  }

  deinit {
    cancelActiveScan()
    channel.setMethodCallHandler(nil)
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "scanQrCode":
      let config = NfceScannerConfig.from(arguments: call.arguments as? [String: Any])
      startScan(config: config, result: result)
    case "cancelScan":
      cancelActiveScan()
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  func cancelActiveScan() {
    currentScanId &+= 1
    let result = pendingResult
    pendingResult = nil
    let controller = activeController
    activeController = nil
    controller?.cancelFromHost()
    result?(["status": "cancelled"])
  }

  private func startScan(config: NfceScannerConfig, result: @escaping FlutterResult) {
    let previousController = activeController
    if pendingResult != nil || previousController != nil {
      cancelActiveScan()
    }

    guard AVCaptureDevice.default(for: .video) != nil else {
      result([
        "status": "unsupported",
        "message": "Nenhuma câmera disponível neste dispositivo. Aponte a câmera do celular para o QR Code da nota, copie o link e cole no campo acima.",
      ])
      return
    }

    currentScanId &+= 1
    let scanId = currentScanId
    pendingResult = result

    let status = AVCaptureDevice.authorizationStatus(for: .video)
    switch status {
    case .authorized:
      presentScannerAfterDismissIfNeeded(
        scanId: scanId,
        config: config,
        dismissing: previousController
      )
    case .notDetermined:
      AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
        DispatchQueue.main.async {
          guard let self = self, self.currentScanId == scanId, self.pendingResult != nil else {
            return
          }
          if granted {
            self.presentScannerAfterDismissIfNeeded(
              scanId: scanId,
              config: config,
              dismissing: previousController
            )
          } else {
            self.finish(scanId: scanId, with: [
              "status": "permission_denied",
              "message": "Permissão de câmera negada. Libere o acesso nas configurações do aparelho ou cole o link manualmente.",
            ])
          }
        }
      }
    case .denied, .restricted:
      finish(scanId: scanId, with: [
        "status": "permission_denied",
        "message": "Permissão de câmera negada. Libere o acesso nas configurações do aparelho ou cole o link manualmente.",
      ])
    @unknown default:
      finish(scanId: scanId, with: [
        "status": "unsupported",
        "message": "A câmera não está disponível nesta versão do sistema.",
      ])
    }
  }

  private func presentScannerAfterDismissIfNeeded(
    scanId: UInt64,
    config: NfceScannerConfig,
    dismissing: UIViewController?
  ) {
    if let dismissing = dismissing, dismissing.presentingViewController != nil {
      dismissing.dismiss(animated: false) { [weak self] in
        guard let self = self, self.currentScanId == scanId, self.pendingResult != nil else {
          return
        }
        self.presentScanner(scanId: scanId, config: config)
      }
      return
    }
    presentScanner(scanId: scanId, config: config)
  }

  private func presentScanner(scanId: UInt64, config: NfceScannerConfig) {
    guard currentScanId == scanId, pendingResult != nil else { return }
    guard let presenter = Self.topViewController() else {
      finish(scanId: scanId, with: [
        "status": "error",
        "message": "Não foi possível abrir o leitor de câmera nesta tela.",
      ])
      return
    }

    let controller = NfceQrScannerViewController(config: config) { [weak self] payload in
      self?.finish(scanId: scanId, with: payload)
    }
    controller.modalPresentationStyle = .fullScreen
    activeController = controller
    presenter.present(controller, animated: true)
  }

  private func finish(scanId: UInt64, with payload: [String: Any]) {
    guard currentScanId == scanId else { return }
    let result = pendingResult
    pendingResult = nil
    activeController = nil
    result?(payload)
  }

  static func topViewController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let activeScene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
    var controller = activeScene?.windows.first(where: \.isKeyWindow)?.rootViewController
      ?? activeScene?.windows.first?.rootViewController
    while let presented = controller?.presentedViewController {
      if presented.isBeingDismissed {
        break
      }
      controller = presented
    }
    return controller
  }
}

private struct NfceScannerConfig {
  let hint: String
  let cancelLabel: String
  let surfaceColor: UIColor
  let onSurfaceColor: UIColor
  let accentColor: UIColor
  let onAccentColor: UIColor
  let frameColor: UIColor

  static func from(arguments: [String: Any]?) -> NfceScannerConfig {
    func colorArg(_ key: String, fallback: UIColor) -> UIColor {
      guard let number = arguments?[key] as? NSNumber else { return fallback }
      let argb = number.uint32Value
      let a = CGFloat((argb >> 24) & 0xFF) / 255.0
      let r = CGFloat((argb >> 16) & 0xFF) / 255.0
      let g = CGFloat((argb >> 8) & 0xFF) / 255.0
      let b = CGFloat(argb & 0xFF) / 255.0
      return UIColor(red: r, green: g, blue: b, alpha: a)
    }

    let hint = (arguments?["hint"] as? String).flatMap { $0.isEmpty ? nil : $0 }
      ?? "Aponte a câmera para o QR Code no rodapé da NFC-e"
    let cancelLabel = (arguments?["cancelLabel"] as? String).flatMap { $0.isEmpty ? nil : $0 }
      ?? "Cancelar"

    return NfceScannerConfig(
      hint: hint,
      cancelLabel: cancelLabel,
      surfaceColor: colorArg("surfaceColor", fallback: UIColor(red: 0.094, green: 0.078, blue: 0.071, alpha: 1.0)),
      onSurfaceColor: colorArg("onSurfaceColor", fallback: .white),
      accentColor: colorArg("accentColor", fallback: UIColor(red: 0.910, green: 0.306, blue: 0.063, alpha: 1.0)),
      onAccentColor: colorArg("onAccentColor", fallback: .white),
      frameColor: colorArg("frameColor", fallback: UIColor(red: 1.0, green: 0.486, blue: 0.220, alpha: 1.0))
    )
  }
}

private final class NfceQrScannerViewController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
  private let config: NfceScannerConfig
  private let onComplete: ([String: Any]) -> Void
  private let captureSession = AVCaptureSession()
  private let sessionQueue = DispatchQueue(label: "io.github.igorgmassi.granapaca.nfce-qr-scanner")
  private let stateLock = NSLock()
  private var previewLayer: AVCaptureVideoPreviewLayer?
  private var metadataOutput: AVCaptureMetadataOutput?
  private var runtimeErrorObserver: NSObjectProtocol?
  private var finished = false
  private var configured = false

  init(config: NfceScannerConfig, onComplete: @escaping ([String: Any]) -> Void) {
    self.config = config
    self.onComplete = onComplete
    super.init(nibName: nil, bundle: nil)
  }

  required init?(coder: NSCoder) {
    nil
  }

  deinit {
    cleanupSession()
  }

  private func isConfigured() -> Bool {
    stateLock.lock()
    defer { stateLock.unlock() }
    return configured
  }

  private func isFinished() -> Bool {
    stateLock.lock()
    defer { stateLock.unlock() }
    return finished
  }

  private func markFinished() -> Bool {
    stateLock.lock()
    defer { stateLock.unlock() }
    if finished {
      return false
    }
    finished = true
    return true
  }

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .black
    setupLayout()
    configureSession()
  }

  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    previewLayer?.frame = view.bounds
    updatePreviewOrientation()
  }

  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    sessionQueue.async { [weak self] in
      guard let self = self, self.isConfigured(), !self.isFinished(), !self.captureSession.isRunning else {
        return
      }
      self.captureSession.startRunning()
    }
  }

  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    cleanupSession()
  }

  override func viewDidDisappear(_ animated: Bool) {
    super.viewDidDisappear(animated)
    if isBeingDismissed && !isFinished() {
      emitAndDismiss(payload: ["status": "cancelled"], shouldDismiss: false, animated: false)
    }
  }

  func cancelFromHost() {
    guard markFinished() else { return }
    cleanupSession()
    if presentingViewController != nil {
      dismiss(animated: false)
    }
  }

  private func updatePreviewOrientation() {
    guard let connection = previewLayer?.connection else { return }
    let interfaceOrientation = view.window?.windowScene?.interfaceOrientation ?? .portrait
    if #available(iOS 17.0, *) {
      let angle: CGFloat
      switch interfaceOrientation {
      case .landscapeLeft:
        angle = 180
      case .landscapeRight:
        angle = 0
      case .portraitUpsideDown:
        angle = 270
      default:
        angle = 90
      }
      if connection.isVideoRotationAngleSupported(angle) {
        connection.videoRotationAngle = angle
      }
    } else if connection.isVideoOrientationSupported {
      switch interfaceOrientation {
      case .landscapeLeft:
        connection.videoOrientation = .landscapeLeft
      case .landscapeRight:
        connection.videoOrientation = .landscapeRight
      case .portraitUpsideDown:
        connection.videoOrientation = .portraitUpsideDown
      default:
        connection.videoOrientation = .portrait
      }
    }
  }

  private func setupLayout() {
    let layer = AVCaptureVideoPreviewLayer(session: captureSession)
    layer.videoGravity = .resizeAspectFill
    layer.frame = view.bounds
    view.layer.addSublayer(layer)
    previewLayer = layer

    let reticle = UIView()
    reticle.translatesAutoresizingMaskIntoConstraints = false
    reticle.backgroundColor = .clear
    reticle.layer.borderColor = config.frameColor.cgColor
    reticle.layer.borderWidth = 3
    reticle.layer.cornerRadius = 20
    reticle.isAccessibilityElement = false
    view.addSubview(reticle)

    let panel = UIView()
    panel.translatesAutoresizingMaskIntoConstraints = false
    panel.backgroundColor = config.surfaceColor
    view.addSubview(panel)

    let hintLabel = UILabel()
    hintLabel.translatesAutoresizingMaskIntoConstraints = false
    hintLabel.text = config.hint
    hintLabel.textColor = config.onSurfaceColor
    hintLabel.font = .preferredFont(forTextStyle: .subheadline)
    hintLabel.adjustsFontForContentSizeCategory = true
    hintLabel.numberOfLines = 0
    hintLabel.textAlignment = .center
    panel.addSubview(hintLabel)

    let cancelButton = UIButton(type: .system)
    cancelButton.translatesAutoresizingMaskIntoConstraints = false
    cancelButton.setTitle(config.cancelLabel, for: .normal)
    cancelButton.setTitleColor(config.onAccentColor, for: .normal)
    cancelButton.backgroundColor = config.accentColor
    cancelButton.titleLabel?.font = .preferredFont(forTextStyle: .headline)
    cancelButton.titleLabel?.adjustsFontForContentSizeCategory = true
    cancelButton.layer.cornerRadius = 24
    cancelButton.accessibilityLabel = config.cancelLabel
    cancelButton.addTarget(self, action: #selector(handleCancelTap), for: .touchUpInside)
    panel.addSubview(cancelButton)

    let preferredWidth = reticle.widthAnchor.constraint(equalToConstant: 240)
    preferredWidth.priority = .defaultHigh
    let preferredCenterY = reticle.centerYAnchor.constraint(
      equalTo: view.safeAreaLayoutGuide.centerYAnchor,
      constant: -32
    )
    preferredCenterY.priority = .defaultHigh

    NSLayoutConstraint.activate([
      reticle.centerXAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerXAnchor),
      preferredCenterY,
      preferredWidth,
      reticle.widthAnchor.constraint(lessThanOrEqualToConstant: 240),
      reticle.heightAnchor.constraint(equalTo: reticle.widthAnchor),
      reticle.topAnchor.constraint(greaterThanOrEqualTo: view.safeAreaLayoutGuide.topAnchor, constant: 16),
      reticle.bottomAnchor.constraint(lessThanOrEqualTo: panel.topAnchor, constant: -16),

      panel.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      panel.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      panel.bottomAnchor.constraint(equalTo: view.bottomAnchor),

      hintLabel.topAnchor.constraint(equalTo: panel.topAnchor, constant: 16),
      hintLabel.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 20),
      hintLabel.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -20),

      cancelButton.topAnchor.constraint(equalTo: hintLabel.bottomAnchor, constant: 12),
      cancelButton.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 20),
      cancelButton.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -20),
      cancelButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 48),
      cancelButton.bottomAnchor.constraint(equalTo: panel.safeAreaLayoutGuide.bottomAnchor, constant: -16),
    ])
  }

  private func configureSession() {
    runtimeErrorObserver = NotificationCenter.default.addObserver(
      forName: NSNotification.Name.AVCaptureSessionRuntimeError,
      object: captureSession,
      queue: .main
    ) { [weak self] _ in
      self?.emitAndDismiss(
        payload: [
          "status": "error",
          "message": "Não foi possível manter a câmera ativa para ler o QR Code.",
        ],
        shouldDismiss: true,
        animated: true
      )
    }

    sessionQueue.async { [weak self] in
      guard let self = self, !self.isFinished() else { return }
      guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
        ?? AVCaptureDevice.default(for: .video)
      else {
        DispatchQueue.main.async {
          self.emitAndDismiss(
            payload: [
              "status": "unsupported",
              "message": "Nenhuma câmera disponível neste dispositivo.",
            ],
            shouldDismiss: true,
            animated: true
          )
        }
        return
      }

      self.captureSession.beginConfiguration()
      do {
        let input = try AVCaptureDeviceInput(device: device)
        guard self.captureSession.canAddInput(input) else {
          self.captureSession.commitConfiguration()
          DispatchQueue.main.async {
            self.emitAndDismiss(
              payload: [
                "status": "error",
                "message": "Não foi possível acessar a câmera para ler o QR Code.",
              ],
              shouldDismiss: true,
              animated: true
            )
          }
          return
        }
        self.captureSession.addInput(input)

        let output = AVCaptureMetadataOutput()
        guard self.captureSession.canAddOutput(output) else {
          self.captureSession.commitConfiguration()
          DispatchQueue.main.async {
            self.emitAndDismiss(
              payload: [
                "status": "error",
                "message": "Não foi possível configurar o leitor de QR Code.",
              ],
              shouldDismiss: true,
              animated: true
            )
          }
          return
        }
        self.captureSession.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: .main)
        if output.availableMetadataObjectTypes.contains(.qr) {
          output.metadataObjectTypes = [.qr]
        } else {
          output.setMetadataObjectsDelegate(nil, queue: nil)
          self.captureSession.commitConfiguration()
          DispatchQueue.main.async {
            self.emitAndDismiss(
              payload: [
                "status": "unsupported",
                "message": "Leitura de QR Code indisponível nesta câmera.",
              ],
              shouldDismiss: true,
              animated: true
            )
          }
          return
        }

        let keepActive: Bool
        self.stateLock.lock()
        if self.finished {
          keepActive = false
        } else {
          self.metadataOutput = output
          self.configured = true
          keepActive = true
        }
        self.stateLock.unlock()

        self.captureSession.commitConfiguration()
        if keepActive {
          self.captureSession.startRunning()
        } else {
          output.setMetadataObjectsDelegate(nil, queue: nil)
        }
      } catch {
        self.captureSession.commitConfiguration()
        DispatchQueue.main.async {
          self.emitAndDismiss(
            payload: [
              "status": "error",
              "message": "Não foi possível iniciar a câmera para ler o QR Code.",
            ],
            shouldDismiss: true,
            animated: true
          )
        }
      }
    }
  }

  @objc private func handleCancelTap() {
    emitAndDismiss(payload: ["status": "cancelled"], shouldDismiss: true, animated: true)
  }

  func metadataOutput(
    _ output: AVCaptureMetadataOutput,
    didOutput metadataObjects: [AVMetadataObject],
    from connection: AVCaptureConnection
  ) {
    guard !isFinished() else { return }
    guard let readable = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
      readable.type == .qr,
      let rawValue = readable.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
      !rawValue.isEmpty
    else {
      return
    }
    emitAndDismiss(
      payload: ["status": "scanned", "rawValue": rawValue],
      shouldDismiss: true,
      animated: true
    )
  }

  private func cleanupSession() {
    if let observer = runtimeErrorObserver {
      NotificationCenter.default.removeObserver(observer)
      runtimeErrorObserver = nil
    }
    stateLock.lock()
    let output = metadataOutput
    metadataOutput = nil
    configured = false
    stateLock.unlock()

    output?.setMetadataObjectsDelegate(nil, queue: nil)
    let session = captureSession
    sessionQueue.async {
      if session.isRunning {
        session.stopRunning()
      }
    }
  }

  private func emitAndDismiss(
    payload: [String: Any],
    shouldDismiss: Bool,
    animated: Bool
  ) {
    guard markFinished() else { return }
    cleanupSession()
    if shouldDismiss, presentingViewController != nil {
      dismiss(animated: animated) { [onComplete] in
        onComplete(payload)
      }
    } else {
      onComplete(payload)
    }
  }
}
