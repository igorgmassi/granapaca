import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var nfceQrScannerPlugin: NfceQrScannerPlugin?
  private var fileTransferPlugin: NativeFileTransferPlugin?
  private var biometricAuthPlugin: NativeBiometricAuthPlugin?
  private var localNotificationsPlugin: NativeLocalNotificationsPlugin?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let qrRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "NfceQrScannerPlugin") {
      nfceQrScannerPlugin = NfceQrScannerPlugin(messenger: qrRegistrar.messenger())
    }
    if let fileRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "NativeFileTransferPlugin") {
      fileTransferPlugin = NativeFileTransferPlugin(messenger: fileRegistrar.messenger())
    }
    if let bioRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "NativeBiometricAuthPlugin") {
      biometricAuthPlugin = NativeBiometricAuthPlugin(messenger: bioRegistrar.messenger())
    }
    if let notifRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "NativeLocalNotificationsPlugin") {
      localNotificationsPlugin = NativeLocalNotificationsPlugin(messenger: notifRegistrar.messenger())
    }
  }
}
