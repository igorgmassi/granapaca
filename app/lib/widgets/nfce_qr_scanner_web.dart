import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:material_ui/material_ui.dart';

import 'nfce_qr_scanner_base.dart';

@JS('document')
external JSObject get _document;

@JS('navigator')
external JSObject get _navigator;

@JS('globalThis')
external JSObject get _globalThis;

/// Browser QR scanner powered by `navigator.mediaDevices.getUserMedia` and the
/// native `BarcodeDetector` API when available, requiring zero external packages.
class WebNfceQrScanner extends NfceQrScanner {
  bool _hasMediaDevices() {
    if (!_navigator.hasProperty('mediaDevices'.toJS).toDart) return false;
    final media = _navigator.getProperty<JSObject?>('mediaDevices'.toJS);
    if (media == null) return false;
    return media.hasProperty('getUserMedia'.toJS).toDart;
  }

  bool _hasBarcodeDetector() {
    return _globalThis.hasProperty('BarcodeDetector'.toJS).toDart &&
        _globalThis.getProperty<JSAny?>('BarcodeDetector'.toJS) != null;
  }

  @override
  bool get isSupported => _hasMediaDevices() && _hasBarcodeDetector();

  @override
  String get unsupportedReason =>
      'Este navegador não oferece suporte automático ao leitor de QR Code '
      '(BarcodeDetector). Aponte a câmera do celular para o QR Code da nota, '
      'copie o link e cole no campo acima.';

  @override
  Future<NfceQrScanResult> scan(BuildContext context) async {
    if (!isSupported) {
      return NfceQrScanResult(
        status: NfceQrScanStatus.unsupported,
        message: unsupportedReason,
      );
    }

    JSObject? stream;
    JSObject? overlay;
    JSObject? cancelButton;
    JSObject? video;
    Timer? pollTimer;
    var cleaned = false;
    var detecting = false;
    final completer = Completer<NfceQrScanResult>();

    late final JSFunction onCancelClick;
    late final JSFunction onKeyDown;

    void stopStream() {
      final activeStream = stream;
      if (activeStream == null) return;
      try {
        final tracks = activeStream.callMethod<JSArray<JSObject>>(
          'getTracks'.toJS,
        );
        final list = tracks.toDart;
        for (final track in list) {
          track.callMethod<JSAny?>('stop'.toJS);
        }
      } catch (_) {}
      stream = null;
    }

    void cleanup() {
      if (cleaned) return;
      cleaned = true;
      pollTimer?.cancel();
      pollTimer = null;
      stopStream();
      try {
        cancelButton?.callMethod<JSAny?>(
          'removeEventListener'.toJS,
          'click'.toJS,
          onCancelClick,
        );
      } catch (_) {}
      try {
        _document.callMethod<JSAny?>(
          'removeEventListener'.toJS,
          'keydown'.toJS,
          onKeyDown,
        );
      } catch (_) {}
      try {
        video?.setProperty('srcObject'.toJS, null);
      } catch (_) {}
      try {
        overlay?.callMethod<JSAny?>('remove'.toJS);
      } catch (_) {}
    }

    void finish(NfceQrScanResult result) {
      if (!completer.isCompleted) {
        completer.complete(result);
      }
      cleanup();
    }

    void cancelClickCallback(JSObject _) {
      finish(const NfceQrScanResult(status: NfceQrScanStatus.cancelled));
    }

    void keyDownCallback(JSObject event) {
      final key = event.getProperty<JSString?>('key'.toJS)?.toDart;
      if (key == 'Escape') {
        finish(const NfceQrScanResult(status: NfceQrScanStatus.cancelled));
      }
    }

    onCancelClick = cancelClickCallback.toJS;
    onKeyDown = keyDownCallback.toJS;

    try {
      final media = _navigator.getProperty<JSObject>('mediaDevices'.toJS);
      final videoConstraints = JSObject()
        ..setProperty('facingMode'.toJS, 'environment'.toJS);
      final constraints = JSObject()
        ..setProperty('video'.toJS, videoConstraints)
        ..setProperty('audio'.toJS, false.toJS);

      stream = await media
          .callMethod<JSPromise<JSObject>>('getUserMedia'.toJS, constraints)
          .toDart;

      final detectorCtor = _globalThis.getProperty<JSFunction>(
        'BarcodeDetector'.toJS,
      );
      final formats = <JSAny>['qr_code'.toJS].toJS;
      final detectorOptions = JSObject()..setProperty('formats'.toJS, formats);
      final detector = detectorCtor.callAsConstructor<JSObject>(
        detectorOptions,
      );

      overlay = _document.callMethod<JSObject>('createElement'.toJS, 'div'.toJS);
      overlay.callMethod<JSAny?>(
        'setAttribute'.toJS,
        'role'.toJS,
        'dialog'.toJS,
      );
      overlay.callMethod<JSAny?>(
        'setAttribute'.toJS,
        'aria-label'.toJS,
        'Leitor de QR Code da NFC-e'.toJS,
      );
      final overlayStyle = overlay.getProperty<JSObject>('style'.toJS);
      overlayStyle.setProperty('position'.toJS, 'fixed'.toJS);
      overlayStyle.setProperty('inset'.toJS, '0'.toJS);
      overlayStyle.setProperty('zIndex'.toJS, '9999'.toJS);
      overlayStyle.setProperty('background'.toJS, 'rgba(15,12,10,0.92)'.toJS);
      overlayStyle.setProperty('display'.toJS, 'flex'.toJS);
      overlayStyle.setProperty('flexDirection'.toJS, 'column'.toJS);
      overlayStyle.setProperty('alignItems'.toJS, 'center'.toJS);
      overlayStyle.setProperty('justifyContent'.toJS, 'center'.toJS);
      overlayStyle.setProperty('gap'.toJS, '16px'.toJS);
      overlayStyle.setProperty('padding'.toJS, '24px'.toJS);

      final hint = _document.callMethod<JSObject>('createElement'.toJS, 'p'.toJS);
      hint.setProperty(
        'textContent'.toJS,
        'Aponte a câmera para o QR Code no rodapé da NFC-e'.toJS,
      );
      final hintStyle = hint.getProperty<JSObject>('style'.toJS);
      hintStyle.setProperty('color'.toJS, '#FAF7F2'.toJS);
      hintStyle.setProperty('fontSize'.toJS, '16px'.toJS);
      hintStyle.setProperty('fontFamily'.toJS, 'sans-serif'.toJS);
      hintStyle.setProperty('margin'.toJS, '0'.toJS);
      hintStyle.setProperty('textAlign'.toJS, 'center'.toJS);

      video = _document.callMethod<JSObject>('createElement'.toJS, 'video'.toJS);
      video.setProperty('autoplay'.toJS, true.toJS);
      video.setProperty('muted'.toJS, true.toJS);
      video.setProperty('playsInline'.toJS, true.toJS);
      video.setProperty('srcObject'.toJS, stream);
      final videoStyle = video.getProperty<JSObject>('style'.toJS);
      videoStyle.setProperty('width'.toJS, 'min(90vw, 420px)'.toJS);
      videoStyle.setProperty('maxHeight'.toJS, '60vh'.toJS);
      videoStyle.setProperty('borderRadius'.toJS, '16px'.toJS);
      videoStyle.setProperty('background'.toJS, '#000'.toJS);
      videoStyle.setProperty('objectFit'.toJS, 'cover'.toJS);

      cancelButton = _document.callMethod<JSObject>(
        'createElement'.toJS,
        'button'.toJS,
      );
      cancelButton.setProperty('type'.toJS, 'button'.toJS);
      cancelButton.setProperty('textContent'.toJS, 'Cancelar'.toJS);
      final btnStyle = cancelButton.getProperty<JSObject>('style'.toJS);
      btnStyle.setProperty('minHeight'.toJS, '48px'.toJS);
      btnStyle.setProperty('padding'.toJS, '12px 24px'.toJS);
      btnStyle.setProperty('borderRadius'.toJS, '999px'.toJS);
      btnStyle.setProperty('border'.toJS, 'none'.toJS);
      btnStyle.setProperty('background'.toJS, '#D9531E'.toJS);
      btnStyle.setProperty('color'.toJS, '#FFFFFF'.toJS);
      btnStyle.setProperty('fontSize'.toJS, '15px'.toJS);
      btnStyle.setProperty('fontWeight'.toJS, '600'.toJS);
      btnStyle.setProperty('cursor'.toJS, 'pointer'.toJS);
      cancelButton.callMethod<JSAny?>(
        'addEventListener'.toJS,
        'click'.toJS,
        onCancelClick,
      );
      _document.callMethod<JSAny?>(
        'addEventListener'.toJS,
        'keydown'.toJS,
        onKeyDown,
      );

      overlay.callMethod<JSAny?>('appendChild'.toJS, hint);
      overlay.callMethod<JSAny?>('appendChild'.toJS, video);
      overlay.callMethod<JSAny?>('appendChild'.toJS, cancelButton);
      final body = _document.getProperty<JSObject?>('body'.toJS);
      if (body == null) {
        finish(
          const NfceQrScanResult(
            status: NfceQrScanStatus.error,
            message: 'Não foi possível abrir o leitor de câmera nesta página.',
          ),
        );
        return await completer.future;
      }
      body.callMethod<JSAny?>('appendChild'.toJS, overlay);

      await video.callMethod<JSPromise<JSAny?>>('play'.toJS).toDart;

      pollTimer = Timer.periodic(const Duration(milliseconds: 280), (_) {
        final activeVideo = video;
        if (cleaned || detecting || activeVideo == null) return;
        detecting = true;
        unawaited(() async {
          try {
            final results = await detector
                .callMethod<JSPromise<JSArray<JSObject>>>(
                  'detect'.toJS,
                  activeVideo,
                )
                .toDart;
            final list = results.toDart;
            for (final code in list) {
              final raw = code.getProperty<JSString?>('rawValue'.toJS)?.toDart;
              if (raw == null || raw.trim().isEmpty) continue;
              final normalized = validateAndNormalizeScannedNfce(raw);
              if (normalized != null) {
                finish(
                  NfceQrScanResult(
                    status: NfceQrScanStatus.scanned,
                    rawValue: normalized,
                  ),
                );
                return;
              }
            }
          } catch (_) {
          } finally {
            detecting = false;
          }
        }());
      });

      return await completer.future;
    } catch (error) {
      cleanup();
      final text = error.toString().toLowerCase();
      if (text.contains('notallowed') || text.contains('permission')) {
        return const NfceQrScanResult(
          status: NfceQrScanStatus.permissionDenied,
          message:
              'Permissão de câmera negada. Libere o acesso à câmera nas '
              'configurações do navegador ou cole o link manualmente.',
        );
      }
      return const NfceQrScanResult(
        status: NfceQrScanStatus.error,
        message:
            'Não foi possível iniciar a câmera para ler o QR Code. '
            'Você ainda pode colar o link ou XML no campo acima.',
      );
    }
  }
}

NfceQrScanner createDefaultNfceQrScanner() => WebNfceQrScanner();
