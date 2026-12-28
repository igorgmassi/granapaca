import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:material_ui/material_ui.dart';

import 'nfce_qr_scanner_base.dart';

@JS('document')
external JSObject get _document;

@JS('window')
external JSObject get _window;

@JS('navigator')
external JSObject get _navigator;

@JS('globalThis')
external JSObject get _globalThis;

/// Browser QR scanner powered by `navigator.mediaDevices.getUserMedia` and the
/// native `BarcodeDetector` API when available, requiring zero external packages.
class WebNfceQrScanner extends NfceQrScanner {
  void Function()? _activeCancel;

  bool _hasMediaDevices() {
    if (!_navigator.hasProperty('mediaDevices'.toJS).toDart) return false;
    final media = _navigator.getProperty<JSObject?>('mediaDevices'.toJS);
    if (media == null) return false;
    return media.hasProperty('getUserMedia'.toJS).toDart;
  }

  bool _hasBarcodeDetector() {
    if (!_globalThis.hasProperty('BarcodeDetector'.toJS).toDart) return false;
    final ctor = _globalThis.getProperty<JSAny?>('BarcodeDetector'.toJS);
    return ctor != null;
  }

  @override
  bool get isSupported => _hasMediaDevices() && _hasBarcodeDetector();

  @override
  String get unsupportedReason =>
      'Este navegador não oferece suporte automático ao leitor de QR Code '
      '(BarcodeDetector). Aponte a câmera do celular para o QR Code da nota, '
      'copie o link e cole no campo acima.';

  @override
  void cancelActiveScan() {
    final cancel = _activeCancel;
    _activeCancel = null;
    cancel?.call();
  }

  Future<bool> _supportsQrCodeFormat(JSObject detectorCtor) async {
    if (!detectorCtor.hasProperty('getSupportedFormats'.toJS).toDart) {
      return true;
    }
    try {
      final formats = await detectorCtor
          .callMethod<JSPromise<JSArray<JSString>>>('getSupportedFormats'.toJS)
          .toDart;
      return formats.toDart.any((f) => f.toDart == 'qr_code');
    } catch (_) {
      return false;
    }
  }

  bool _isPermissionDeniedError(Object error) {
    try {
      if (error.isA<JSObject>()) {
        final name = (error as JSObject)
            .getProperty<JSString?>('name'.toJS)
            ?.toDart
            .toLowerCase();
        if (name == 'notallowederror' || name == 'permissiondeniederror') {
          return true;
        }
      }
    } catch (_) {}
    final text = error.toString().toLowerCase();
    return text.contains('notallowed') || text.contains('permission');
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

    JSObject? stream;
    JSObject? overlay;
    JSObject? cancelButton;
    JSObject? video;
    JSObject? previousFocus;
    Timer? pollTimer;
    var cleaned = false;
    var detecting = false;
    final completer = Completer<NfceQrScanResult>();

    late final JSFunction onCancelClick;
    late final JSFunction onKeyDown;
    late final JSFunction onPopState;
    var listenersAttached = false;

    void stopStream() {
      final activeStream = stream;
      if (activeStream == null) return;
      try {
        final tracks = activeStream.callMethod<JSArray<JSObject>>(
          'getTracks'.toJS,
        );
        for (final track in tracks.toDart) {
          track.callMethod<JSAny?>('stop'.toJS);
        }
      } catch (_) {}
      stream = null;
    }

    void cleanup() {
      if (cleaned) return;
      cleaned = true;
      _activeCancel = null;
      pollTimer?.cancel();
      pollTimer = null;
      stopStream();
      if (listenersAttached) {
        listenersAttached = false;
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
          _window.callMethod<JSAny?>(
            'removeEventListener'.toJS,
            'popstate'.toJS,
            onPopState,
          );
        } catch (_) {}
      }
      try {
        video?.callMethod<JSAny?>('pause'.toJS);
        video?.setProperty('srcObject'.toJS, null);
      } catch (_) {}
      try {
        overlay?.callMethod<JSAny?>('remove'.toJS);
      } catch (_) {}
      try {
        previousFocus?.callMethod<JSAny?>('focus'.toJS);
      } catch (_) {}
    }

    void finish(NfceQrScanResult result) {
      if (!completer.isCompleted) {
        completer.complete(result);
      }
      cleanup();
    }

    _activeCancel = () =>
        finish(const NfceQrScanResult(status: NfceQrScanStatus.cancelled));

    void cancelClickCallback(JSObject _) {
      finish(const NfceQrScanResult(status: NfceQrScanStatus.cancelled));
    }

    void keyDownCallback(JSObject event) {
      final key = event.getProperty<JSString?>('key'.toJS)?.toDart;
      if (key == 'Escape') {
        finish(const NfceQrScanResult(status: NfceQrScanStatus.cancelled));
      }
    }

    void popStateCallback(JSObject _) {
      finish(const NfceQrScanResult(status: NfceQrScanStatus.cancelled));
    }

    onCancelClick = cancelClickCallback.toJS;
    onKeyDown = keyDownCallback.toJS;
    onPopState = popStateCallback.toJS;

    try {
      final detectorCtor = _globalThis.getProperty<JSFunction>(
        'BarcodeDetector'.toJS,
      );
      final qrSupported = await _supportsQrCodeFormat(detectorCtor);
      if (!qrSupported) {
        cleanup();
        return NfceQrScanResult(
          status: NfceQrScanStatus.unsupported,
          message: unsupportedReason,
        );
      }
      if (!context.mounted) {
        cleanup();
        return const NfceQrScanResult(status: NfceQrScanStatus.cancelled);
      }

      final media = _navigator.getProperty<JSObject>('mediaDevices'.toJS);
      final videoConstraints = JSObject()
        ..setProperty('facingMode'.toJS, 'environment'.toJS);
      final constraints = JSObject()
        ..setProperty('video'.toJS, videoConstraints)
        ..setProperty('audio'.toJS, false.toJS);

      stream = await media
          .callMethod<JSPromise<JSObject>>('getUserMedia'.toJS, constraints)
          .toDart;
      if (!context.mounted || cleaned) {
        cleanup();
        return const NfceQrScanResult(status: NfceQrScanStatus.cancelled);
      }

      final formats = <JSAny>['qr_code'.toJS].toJS;
      final detectorOptions = JSObject()..setProperty('formats'.toJS, formats);
      final detector = detectorCtor.callAsConstructor<JSObject>(
        detectorOptions,
      );

      previousFocus = _document.getProperty<JSObject?>('activeElement'.toJS);

      overlay = _document.callMethod<JSObject>('createElement'.toJS, 'div'.toJS);
      overlay.callMethod<JSAny?>(
        'setAttribute'.toJS,
        'role'.toJS,
        'dialog'.toJS,
      );
      overlay.callMethod<JSAny?>(
        'setAttribute'.toJS,
        'aria-modal'.toJS,
        'true'.toJS,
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
      video.callMethod<JSAny?>(
        'setAttribute'.toJS,
        'playsinline'.toJS,
        ''.toJS,
      );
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
      btnStyle.setProperty('background'.toJS, '#B83E0E'.toJS);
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
      _window.callMethod<JSAny?>(
        'addEventListener'.toJS,
        'popstate'.toJS,
        onPopState,
      );
      listenersAttached = true;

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
      cancelButton.callMethod<JSAny?>('focus'.toJS);

      await video.callMethod<JSPromise<JSAny?>>('play'.toJS).toDart;
      if (!context.mounted || cleaned) {
        cleanup();
        return const NfceQrScanResult(status: NfceQrScanStatus.cancelled);
      }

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
            if (cleaned) return;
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
              hint.setProperty(
                'textContent'.toJS,
                'QR Code lido não é de uma NFC-e. Aponte para o código no rodapé da nota.'.toJS,
              );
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
      if (_isPermissionDeniedError(error)) {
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
