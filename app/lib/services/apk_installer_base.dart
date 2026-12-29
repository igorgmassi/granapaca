import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'app_update_service.dart';

enum ApkInstallStatus {
  installerLaunched,
  openedExternalLink,
  permissionRequired,
  sha256Mismatch,
  cancelled,
  untrustedUrl,
  unsupportedPlatform,
  error,
}

class ApkDownloadProgress {
  const ApkDownloadProgress({required this.receivedBytes, this.totalBytes});

  final int receivedBytes;
  final int? totalBytes;

  double? get fraction {
    final total = totalBytes;
    if (total == null || total <= 0) return null;
    final ratio = receivedBytes / total;
    if (ratio < 0) return 0;
    if (ratio > 1) return 1;
    return ratio;
  }
}

class ApkInstallResult {
  const ApkInstallResult({
    required this.status,
    required this.message,
    this.expectedSha256,
    this.computedSha256,
    this.bytesDownloaded,
    this.openedUrl,
    this.httpStatusCode,
  });

  final ApkInstallStatus status;
  final String message;
  final String? expectedSha256;
  final String? computedSha256;
  final int? bytesDownloaded;
  final Uri? openedUrl;
  final int? httpStatusCode;

  bool get isSuccess =>
      status == ApkInstallStatus.installerLaunched ||
      status == ApkInstallStatus.openedExternalLink;
}

class ApkDownloadCancelToken {
  bool _cancelled = false;
  final List<void Function()> _listeners = <void Function()>[];

  bool get isCancelled => _cancelled;

  void addListener(void Function() listener) {
    if (_cancelled) {
      listener();
      return;
    }
    _listeners.add(listener);
  }

  void removeListener(void Function() listener) {
    _listeners.remove(listener);
  }

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    final snapshot = List<void Function()>.of(_listeners);
    _listeners.clear();
    for (final listener in snapshot) {
      listener();
    }
  }
}

typedef ApkDownloadProgressCallback = void Function(ApkDownloadProgress progress);

abstract class ApkInstaller {
  bool get canInstallDirectly;

  bool get canOpenOfficialLink;

  Future<ApkInstallResult> downloadAndInstall(
    AppUpdateRelease release, {
    ApkDownloadProgressCallback? onProgress,
    ApkDownloadCancelToken? cancelToken,
  });

  Future<ApkInstallResult> openOfficialDownload(
    AppUpdateRelease release, {
    bool preferReleasePage = false,
  });

  Future<bool> openInstallPermissionSettings();

  void dispose();
}

Uri? selectTrustedOfficialUri(
  AppUpdateRelease release, {
  bool preferReleasePage = false,
}) {
  final primary = preferReleasePage ? release.releaseUrl : release.apkUrl;
  final fallback = preferReleasePage ? release.apkUrl : release.releaseUrl;

  if (AppUpdateService.tryParseTrustedAssetUrl(primary.toString()) != null) {
    return primary;
  }
  if (AppUpdateService.tryParseTrustedAssetUrl(fallback.toString()) != null) {
    return fallback;
  }
  return null;
}

bool constantTimeEqualsHex(String expectedHex, String actualHex) {
  final a = expectedHex.toLowerCase();
  final b = actualHex.toLowerCase();
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
  }
  return diff == 0;
}

class Sha256StreamingHasher {
  Sha256StreamingHasher() {
    reset();
  }

  static const int _blockSize = 64;
  static const int _mask32 = 0xFFFFFFFF;
  static final List<int> _primes = _generateFirstPrimes(64);
  static final Uint32List _initialHash = _computeSqrtFractions(8);
  static final Uint32List _roundConstants = _computeCubeRootFractions(64);

  final Uint8List _buffer = Uint8List(_blockSize);
  final Uint32List _schedule = Uint32List(64);
  final Uint32List _state = Uint32List(8);
  int _bufferLength = 0;
  int _totalBytes = 0;
  bool _finalized = false;

  void reset() {
    _state.setRange(0, 8, _initialHash);
    _bufferLength = 0;
    _totalBytes = 0;
    _finalized = false;
  }

  void add(List<int> chunk, [int start = 0, int? end]) {
    if (_finalized) {
      throw StateError('SHA-256 hasher has already been finalized.');
    }
    final limit = end ?? chunk.length;
    var offset = start;
    while (offset < limit) {
      final space = _blockSize - _bufferLength;
      final remaining = limit - offset;
      final take = remaining < space ? remaining : space;
      for (var i = 0; i < take; i++) {
        _buffer[_bufferLength + i] = chunk[offset + i] & 0xFF;
      }
      _bufferLength += take;
      offset += take;
      _totalBytes += take;
      if (_bufferLength == _blockSize) {
        _compressBlock(_buffer, 0);
        _bufferLength = 0;
      }
    }
  }

  String finishHex() {
    if (_finalized) {
      throw StateError('SHA-256 hasher has already been finalized.');
    }
    _finalized = true;

    final bitLen = _totalBytes * 8;
    _buffer[_bufferLength++] = 0x80;

    if (_bufferLength > _blockSize - 8) {
      while (_bufferLength < _blockSize) {
        _buffer[_bufferLength++] = 0;
      }
      _compressBlock(_buffer, 0);
      _bufferLength = 0;
    }

    while (_bufferLength < _blockSize - 8) {
      _buffer[_bufferLength++] = 0;
    }

    final hi = bitLen ~/ 4294967296;
    final lo = bitLen & _mask32;
    _buffer[56] = (hi >>> 24) & 0xFF;
    _buffer[57] = (hi >>> 16) & 0xFF;
    _buffer[58] = (hi >>> 8) & 0xFF;
    _buffer[59] = hi & 0xFF;
    _buffer[60] = (lo >>> 24) & 0xFF;
    _buffer[61] = (lo >>> 16) & 0xFF;
    _buffer[62] = (lo >>> 8) & 0xFF;
    _buffer[63] = lo & 0xFF;

    _compressBlock(_buffer, 0);

    final out = StringBuffer();
    for (var i = 0; i < 8; i++) {
      out.write(_state[i].toRadixString(16).padLeft(8, '0'));
    }
    return out.toString();
  }

  void _compressBlock(Uint8List block, int offset) {
    for (var i = 0; i < 16; i++) {
      final idx = offset + i * 4;
      _schedule[i] =
          ((block[idx] << 24) |
              (block[idx + 1] << 16) |
              (block[idx + 2] << 8) |
              block[idx + 3]) &
          _mask32;
    }
    for (var i = 16; i < 64; i++) {
      final w15 = _schedule[i - 15];
      final w2 = _schedule[i - 2];
      final s0 = _rotr32(w15, 7) ^ _rotr32(w15, 18) ^ (w15 >>> 3);
      final s1 = _rotr32(w2, 17) ^ _rotr32(w2, 19) ^ (w2 >>> 10);
      _schedule[i] =
          (_schedule[i - 16] + s0 + _schedule[i - 7] + s1) & _mask32;
    }

    var a = _state[0];
    var b = _state[1];
    var c = _state[2];
    var d = _state[3];
    var e = _state[4];
    var f = _state[5];
    var g = _state[6];
    var h = _state[7];

    for (var i = 0; i < 64; i++) {
      final sum1 = _rotr32(e, 6) ^ _rotr32(e, 11) ^ _rotr32(e, 25);
      final ch = (e & f) ^ ((~e & _mask32) & g);
      final temp1 = (h + sum1 + ch + _roundConstants[i] + _schedule[i]) & _mask32;
      final sum0 = _rotr32(a, 2) ^ _rotr32(a, 13) ^ _rotr32(a, 22);
      final maj = (a & b) ^ (a & c) ^ (b & c);
      final temp2 = (sum0 + maj) & _mask32;

      h = g;
      g = f;
      f = e;
      e = (d + temp1) & _mask32;
      d = c;
      c = b;
      b = a;
      a = (temp1 + temp2) & _mask32;
    }

    _state[0] = (_state[0] + a) & _mask32;
    _state[1] = (_state[1] + b) & _mask32;
    _state[2] = (_state[2] + c) & _mask32;
    _state[3] = (_state[3] + d) & _mask32;
    _state[4] = (_state[4] + e) & _mask32;
    _state[5] = (_state[5] + f) & _mask32;
    _state[6] = (_state[6] + g) & _mask32;
    _state[7] = (_state[7] + h) & _mask32;
  }

  static int _rotr32(int value, int shift) =>
      ((value >>> shift) | (value << (32 - shift))) & _mask32;

  static List<int> _generateFirstPrimes(int count) {
    final result = <int>[];
    var candidate = 2;
    while (result.length < count) {
      var prime = true;
      for (var d = 2; d * d <= candidate; d++) {
        if (candidate % d == 0) {
          prime = false;
          break;
        }
      }
      if (prime) result.add(candidate);
      candidate++;
    }
    return result;
  }

  static Uint32List _computeSqrtFractions(int count) {
    final out = Uint32List(count);
    for (var i = 0; i < count; i++) {
      final root = math.sqrt(_primes[i]);
      final frac = root - root.floorToDouble();
      out[i] = (frac * 4294967296.0).floor() & _mask32;
    }
    return out;
  }

  static Uint32List _computeCubeRootFractions(int count) {
    final out = Uint32List(count);
    for (var i = 0; i < count; i++) {
      final root = _cubeRoot(_primes[i].toDouble());
      final frac = root - root.floorToDouble();
      out[i] = (frac * 4294967296.0).floor() & _mask32;
    }
    return out;
  }

  static double _cubeRoot(double x) {
    var guess = math.pow(x, 1.0 / 3.0).toDouble();
    for (var i = 0; i < 6; i++) {
      guess = (2.0 * guess + x / (guess * guess)) / 3.0;
    }
    return guess;
  }
}

class StubApkInstaller implements ApkInstaller {
  const StubApkInstaller();

  @override
  bool get canInstallDirectly => false;

  @override
  bool get canOpenOfficialLink => false;

  @override
  Future<ApkInstallResult> downloadAndInstall(
    AppUpdateRelease release, {
    ApkDownloadProgressCallback? onProgress,
    ApkDownloadCancelToken? cancelToken,
  }) async {
    return const ApkInstallResult(
      status: ApkInstallStatus.unsupportedPlatform,
      message:
          'A instalação automática do APK não está disponível nesta plataforma.',
    );
  }

  @override
  Future<ApkInstallResult> openOfficialDownload(
    AppUpdateRelease release, {
    bool preferReleasePage = false,
  }) async {
    final uri = selectTrustedOfficialUri(
      release,
      preferReleasePage: preferReleasePage,
    );
    if (uri == null) {
      return const ApkInstallResult(
        status: ApkInstallStatus.untrustedUrl,
        message: 'Endereço oficial de download inválido ou não confiável.',
      );
    }
    return ApkInstallResult(
      status: ApkInstallStatus.unsupportedPlatform,
      openedUrl: uri,
      message:
          'A abertura automática do link não está disponível nesta plataforma.',
    );
  }

  @override
  Future<bool> openInstallPermissionSettings() async => false;

  @override
  void dispose() {}
}
