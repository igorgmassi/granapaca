import 'package:material_ui/material_ui.dart';

import 'nfce_qr_scanner_base.dart';
import 'nfce_qr_scanner_stub.dart'
    if (dart.library.js_interop) 'nfce_qr_scanner_web.dart'
    if (dart.library.io) 'nfce_qr_scanner_io.dart'
    as impl;

export 'nfce_qr_scanner_base.dart';

NfceQrScanner _activeScanner = impl.createDefaultNfceQrScanner();

NfceQrScanner get nfceQrScanner => _activeScanner;

/// Registers a native/plugin or test [NfceQrScanner]; pass `null` to restore
/// the platform default.
void registerNfceQrScanner(NfceQrScanner? scanner) {
  _activeScanner = scanner ?? impl.createDefaultNfceQrScanner();
}

/// Accessible camera scan button delegating to the registered [NfceQrScanner].
class NfceQrScanButton extends StatelessWidget {
  const NfceQrScanButton({
    super.key,
    required this.busy,
    this.disabled = false,
    required this.onPressed,
  });

  final bool busy;
  final bool disabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      key: const Key('nfce_scan_qr_button'),
      onPressed: (busy || disabled) ? null : onPressed,
      icon: const Icon(Icons.qr_code_scanner_rounded),
      label: Text(busy ? 'Abrindo câmera...' : 'Ler QR Code pela câmera'),
    );
  }
}
