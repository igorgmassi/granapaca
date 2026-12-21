import 'package:material_ui/material_ui.dart';

const int maxScannedNfceLength = 2 * 1024 * 1024;

enum NfceQrScanStatus {
  scanned,
  cancelled,
  unsupported,
  permissionDenied,
  error,
}

class NfceQrScanResult {
  const NfceQrScanResult({
    required this.status,
    this.rawValue,
    this.message,
  });

  final NfceQrScanStatus status;
  final String? rawValue;
  final String? message;

  bool get isScanned =>
      status == NfceQrScanStatus.scanned &&
      rawValue != null &&
      rawValue!.trim().isNotEmpty;
}

/// Pluggable contract for reading NFC-e QR codes from a camera or platform
/// scanner without coupling `ReceiptsExportScreen` to a native package.
abstract class NfceQrScanner {
  bool get isSupported;

  String get unsupportedReason;

  Future<NfceQrScanResult> scan(BuildContext context);

  /// Cancels any active scan session and releases platform camera resources.
  void cancelActiveScan() {}
}

final RegExp _dangerousXmlDirective = RegExp(
  r'<!\s*(?:doctype|entity|element|attlist|notation)\b|<\?\s*xml-stylesheet\b',
  caseSensitive: false,
);
final RegExp _accessKey44 = RegExp(r'(?<!\d)\d{44}(?!\d)');

/// Validates and normalizes scanned NFC-e QR payload text (HTTPS/HTTP SEFAZ URL
/// containing a 44-digit access key, NFC-e XML fragment, or bare 44-digit key)
/// while blocking unsafe URI schemes and XML directives.
String? validateAndNormalizeScannedNfce(String raw) {
  if (raw.length > maxScannedNfceLength) {
    return null;
  }
  final trimmed = raw.trim();
  if (trimmed.isEmpty) {
    return null;
  }
  final lower = trimmed.toLowerCase();
  if (lower.startsWith('javascript:') ||
      lower.startsWith('data:') ||
      lower.startsWith('vbscript:') ||
      lower.startsWith('file:')) {
    return null;
  }
  if (trimmed.startsWith('<')) {
    if (_dangerousXmlDirective.hasMatch(trimmed)) {
      return null;
    }
    if (!trimmed.contains('<prod') &&
        !trimmed.contains('<NFe') &&
        !trimmed.contains('<infNFe')) {
      return null;
    }
    return trimmed;
  }
  final compactDigits = trimmed.replaceAll(RegExp(r'\s+'), '');
  if (RegExp(r'^\d{44}$').hasMatch(compactDigits)) {
    return compactDigits;
  }
  final uri = Uri.tryParse(trimmed);
  if (uri != null &&
      (uri.scheme == 'https' || uri.scheme == 'http') &&
      uri.host.isNotEmpty &&
      uri.userInfo.isEmpty &&
      _accessKey44.hasMatch(trimmed)) {
    return trimmed;
  }
  return null;
}

bool looksLikeNfceQrOrXml(String raw) =>
    validateAndNormalizeScannedNfce(raw) != null;
