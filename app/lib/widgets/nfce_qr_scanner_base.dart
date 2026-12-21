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
}

/// Validates and normalizes scanned NFC-e QR payload text (HTTPS/HTTP SEFAZ URL,
/// XML fragment, or 44-digit access key) while blocking unsafe URI schemes.
String? validateAndNormalizeScannedNfce(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty || trimmed.length > maxScannedNfceLength) {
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
    if (lower.contains('<!doctype') || lower.contains('<!entity')) {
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
      uri.host.isNotEmpty) {
    return trimmed;
  }
  return null;
}

bool looksLikeNfceQrOrXml(String raw) =>
    validateAndNormalizeScannedNfce(raw) != null;
