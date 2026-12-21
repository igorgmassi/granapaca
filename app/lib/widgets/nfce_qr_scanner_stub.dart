import 'package:material_ui/material_ui.dart';

import 'nfce_qr_scanner_base.dart';

/// Fallback scanner used on desktop/mobile builds until a native camera plugin
/// is registered through [registerNfceQrScanner].
class FallbackNfceQrScanner extends NfceQrScanner {
  @override
  bool get isSupported => false;

  @override
  String get unsupportedReason =>
      'A leitura direta pela câmera nesta plataforma ainda aguarda o plugin '
      'nativo. Aponte a câmera do celular para o QR Code da nota, copie o link '
      'e cole no campo acima.';

  @override
  Future<NfceQrScanResult> scan(BuildContext context) async => NfceQrScanResult(
    status: NfceQrScanStatus.unsupported,
    message: unsupportedReason,
  );
}

NfceQrScanner createDefaultNfceQrScanner() => FallbackNfceQrScanner();
