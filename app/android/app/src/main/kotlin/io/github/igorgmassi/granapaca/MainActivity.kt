package io.github.igorgmassi.granapaca

import android.content.Intent
import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var nfceQrScannerHandler: NfceQrScannerHandler? = null
    private var fileTransferHandler: NativeFileTransferHandler? = null
    private var biometricAuthHandler: NativeBiometricAuthHandler? = null
    private var localNotificationsHandler: NativeLocalNotificationsHandler? = null
    private var sensitiveClipboardHandler: SensitiveClipboardHandler? = null
    private var apkInstallerHandler: ApkInstallerHandler? = null
    private var secureKeystoreHandler: NativeKeystoreHandler? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // RF-04: hide app content from Android recents thumbnails and block screenshots.
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        nfceQrScannerHandler?.onDestroy()
        fileTransferHandler?.onDestroy()
        biometricAuthHandler?.onDestroy()
        localNotificationsHandler?.onDestroy()
        sensitiveClipboardHandler?.onDestroy()
        apkInstallerHandler?.onDestroy()
        secureKeystoreHandler?.onDestroy()
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        nfceQrScannerHandler = NfceQrScannerHandler(this, messenger)
        fileTransferHandler = NativeFileTransferHandler(this, messenger)
        biometricAuthHandler = NativeBiometricAuthHandler(this, messenger)
        localNotificationsHandler = NativeLocalNotificationsHandler(this, messenger)
        sensitiveClipboardHandler = SensitiveClipboardHandler(this, messenger)
        apkInstallerHandler = ApkInstallerHandler(this, messenger)
        secureKeystoreHandler = NativeKeystoreHandler(this, messenger)
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (fileTransferHandler?.onActivityResult(requestCode, resultCode, data) == true) {
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        if (nfceQrScannerHandler?.onRequestPermissionsResult(requestCode, grantResults) == true) {
            return
        }
        if (localNotificationsHandler?.onRequestPermissionsResult(requestCode, grantResults) == true) {
            return
        }
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    override fun onPause() {
        nfceQrScannerHandler?.onPause()
        super.onPause()
    }

    override fun onDestroy() {
        nfceQrScannerHandler?.onDestroy()
        nfceQrScannerHandler = null
        fileTransferHandler?.onDestroy()
        fileTransferHandler = null
        biometricAuthHandler?.onDestroy()
        biometricAuthHandler = null
        localNotificationsHandler?.onDestroy()
        localNotificationsHandler = null
        sensitiveClipboardHandler?.onDestroy()
        sensitiveClipboardHandler = null
        apkInstallerHandler?.onDestroy()
        apkInstallerHandler = null
        secureKeystoreHandler?.onDestroy()
        secureKeystoreHandler = null
        super.onDestroy()
    }
}
