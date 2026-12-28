package io.github.igorgmassi.granapaca

import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var nfceQrScannerHandler: NfceQrScannerHandler? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // RF-04: hide app content from Android recents thumbnails and block screenshots.
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        nfceQrScannerHandler?.onDestroy()
        nfceQrScannerHandler = NfceQrScannerHandler(
            this,
            flutterEngine.dartExecutor.binaryMessenger,
        )
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        if (nfceQrScannerHandler?.onRequestPermissionsResult(requestCode, grantResults) == true) {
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
        super.onDestroy()
    }
}
