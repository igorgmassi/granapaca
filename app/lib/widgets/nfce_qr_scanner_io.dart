import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/grana_theme.dart';
import 'nfce_qr_scanner_base.dart';

const String nfceQrScannerChannelName =
    'io.github.igorgmassi.granapaca/nfce_qr_scanner';

class NativeNfceQrScanner extends NfceQrScanner {
  NativeNfceQrScanner({
    MethodChannel? channel,
    bool Function()? isMobilePlatform,
  }) : _channel = channel ?? const MethodChannel(nfceQrScannerChannelName),
       _isMobilePlatform =
           isMobilePlatform ?? (() => Platform.isAndroid || Platform.isIOS);

  final MethodChannel _channel;
  final bool Function() _isMobilePlatform;

  Completer<NfceQrScanResult>? _activeCompleter;
  int _scanGeneration = 0;

  @override
  bool get isSupported => _isMobilePlatform();

  @override
  String get unsupportedReason =>
      'A leitura direta pela câmera não está disponível neste dispositivo. '
      'Aponte a câmera do celular para o QR Code da nota, copie o link '
      'e cole no campo acima.';

  @override
  void cancelActiveScan() {
    _scanGeneration++;
    final pending = _activeCompleter;
    _activeCompleter = null;
    if (pending != null && !pending.isCompleted) {
      pending.complete(
        const NfceQrScanResult(status: NfceQrScanStatus.cancelled),
      );
      unawaited(_invokeCancelNative());
    }
  }

  Future<void> _invokeCancelNative() async {
    try {
      await _channel.invokeMethod<void>('cancelScan');
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }

  @override
  Future<NfceQrScanResult> scan(BuildContext context) async {
    if (!isSupported) {
      return NfceQrScanResult(
        status: NfceQrScanStatus.unsupported,
        message: unsupportedReason,
      );
    }

    cancelActiveScan();
    final generation = ++_scanGeneration;
    final completer = Completer<NfceQrScanResult>();
    _activeCompleter = completer;

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tokens = theme.extension<GranaTokens>();
    final useSchemePrimary = tokens == null || tokens.highContrast;
    final arguments = <String, Object>{
      'hint': 'Aponte a câmera para o QR Code no rodapé da NFC-e',
      'cancelLabel': 'Cancelar',
      'surfaceColor': scheme.surface.toARGB32(),
      'onSurfaceColor': scheme.onSurface.toARGB32(),
      'accentColor': (useSchemePrimary ? scheme.primary : tokens.accentPillEnd)
          .toARGB32(),
      'onAccentColor': (useSchemePrimary ? scheme.onPrimary : Colors.white)
          .toARGB32(),
      'frameColor': (useSchemePrimary ? scheme.primary : tokens.accentPillStart)
          .toARGB32(),
    };

    unawaited(_runNativeScan(context, generation, completer, arguments));
    return completer.future;
  }

  Future<void> _runNativeScan(
    BuildContext context,
    int generation,
    Completer<NfceQrScanResult> completer,
    Map<String, Object> arguments,
  ) async {
    try {
      final response = await _channel.invokeMapMethod<String, dynamic>(
        'scanQrCode',
        arguments,
      );
      if (completer.isCompleted || generation != _scanGeneration) {
        return;
      }
      if (!context.mounted) {
        unawaited(_invokeCancelNative());
        completer.complete(
          const NfceQrScanResult(status: NfceQrScanStatus.cancelled),
        );
        return;
      }
      completer.complete(_parseResponse(response));
    } on MissingPluginException {
      if (!completer.isCompleted && generation == _scanGeneration) {
        completer.complete(
          NfceQrScanResult(
            status: NfceQrScanStatus.unsupported,
            message: unsupportedReason,
          ),
        );
      }
    } on PlatformException catch (error) {
      if (!completer.isCompleted && generation == _scanGeneration) {
        completer.complete(_mapPlatformException(error));
      }
    } catch (_) {
      if (!completer.isCompleted && generation == _scanGeneration) {
        completer.complete(
          const NfceQrScanResult(
            status: NfceQrScanStatus.error,
            message:
                'Não foi possível iniciar a câmera para ler o QR Code. '
                'Você ainda pode colar o link ou XML no campo acima.',
          ),
        );
      }
    } finally {
      if (generation == _scanGeneration &&
          identical(_activeCompleter, completer)) {
        _activeCompleter = null;
      }
    }
  }

  NfceQrScanResult _parseResponse(Map<String, dynamic>? response) {
    if (response == null) {
      return const NfceQrScanResult(status: NfceQrScanStatus.cancelled);
    }
    final status = (response['status'] as String?)?.trim().toLowerCase();
    final message = (response['message'] as String?)?.trim();
    switch (status) {
      case 'scanned':
        final rawValue = response['rawValue'] as String?;
        final normalized = rawValue == null
            ? null
            : validateAndNormalizeScannedNfce(rawValue);
        if (normalized == null) {
          return const NfceQrScanResult(
            status: NfceQrScanStatus.error,
            message:
                'O QR Code lido não parece ser uma URL da SEFAZ, chave de 44 dígitos ou XML válido de NFC-e.',
          );
        }
        return NfceQrScanResult(
          status: NfceQrScanStatus.scanned,
          rawValue: normalized,
        );
      case 'cancelled':
        return const NfceQrScanResult(status: NfceQrScanStatus.cancelled);
      case 'permission_denied':
        return NfceQrScanResult(
          status: NfceQrScanStatus.permissionDenied,
          message: (message != null && message.isNotEmpty)
              ? message
              : 'Permissão de câmera negada. Libere o acesso nas configurações '
                    'do aparelho ou cole o link manualmente.',
        );
      case 'unsupported':
        return NfceQrScanResult(
          status: NfceQrScanStatus.unsupported,
          message: (message != null && message.isNotEmpty)
              ? message
              : unsupportedReason,
        );
      default:
        return NfceQrScanResult(
          status: NfceQrScanStatus.error,
          message: (message != null && message.isNotEmpty)
              ? message
              : 'Não foi possível ler o QR Code pela câmera. '
                    'Cole o link ou XML no campo acima.',
        );
    }
  }

  NfceQrScanResult _mapPlatformException(PlatformException error) {
    final code = error.code.trim().toLowerCase();
    final message = error.message?.trim();
    switch (code) {
      case 'permission_denied':
      case 'camera_access_denied':
        return NfceQrScanResult(
          status: NfceQrScanStatus.permissionDenied,
          message: (message != null && message.isNotEmpty)
              ? message
              : 'Permissão de câmera negada. Libere o acesso nas configurações '
                    'do aparelho ou cole o link manualmente.',
        );
      case 'cancelled':
        return const NfceQrScanResult(status: NfceQrScanStatus.cancelled);
      case 'unsupported':
      case 'no_camera':
        return NfceQrScanResult(
          status: NfceQrScanStatus.unsupported,
          message: (message != null && message.isNotEmpty)
              ? message
              : unsupportedReason,
        );
      default:
        return NfceQrScanResult(
          status: NfceQrScanStatus.error,
          message: (message != null && message.isNotEmpty)
              ? message
              : 'Não foi possível iniciar a câmera para ler o QR Code. '
                    'Você ainda pode colar o link ou XML no campo acima.',
        );
    }
  }
}

NfceQrScanner createDefaultNfceQrScanner() => NativeNfceQrScanner();
