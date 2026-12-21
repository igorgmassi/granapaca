import 'dart:typed_data';

import 'gpaca_gzip_pure.dart';

bool get isGpacaGzipSupported => true;

Uint8List gpacaGzipEncode(Uint8List input) => gpacaPureGzipEncode(input);

Uint8List gpacaGzipDecode(
  Uint8List input, {
  int maxOutputBytes = 32 * 1024 * 1024,
}) => gpacaPureGzipDecode(input, maxOutputBytes: maxOutputBytes);
