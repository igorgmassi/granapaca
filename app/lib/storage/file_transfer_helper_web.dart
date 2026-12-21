import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'file_transfer_helper_base.dart';

@JS('document')
external JSObject get _document;

@JS('URL')
external JSObject get _urlApi;

@JS('Blob')
external JSFunction get _blobConstructor;

class WebFileTransferDriver extends FileTransferDriver {
  @override
  bool get supportsNativeSave => true;

  @override
  bool get supportsNativePick => true;

  @override
  Future<FileSaveResult> saveBytes({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
  }) async {
    final safeName = sanitizeTransferFileName(fileName);
    if (bytes.isEmpty) {
      throw const FileTransferException(
        code: 'empty_file',
        message: 'Não há conteúdo para baixar.',
      );
    }

    final parts = <JSAny>[bytes.toJS].toJS;
    final options = JSObject()..setProperty('type'.toJS, mimeType.toJS);
    final blob = _blobConstructor.callAsConstructor<JSObject>(parts, options);
    final objectUrl = _urlApi
        .callMethod<JSString>('createObjectURL'.toJS, blob)
        .toDart;

    JSObject? anchor;
    var scheduledRevoke = false;
    try {
      anchor = _document.callMethod<JSObject>('createElement'.toJS, 'a'.toJS);
      anchor.setProperty('href'.toJS, objectUrl.toJS);
      anchor.setProperty('download'.toJS, safeName.toJS);
      anchor.callMethod<JSAny?>('setAttribute'.toJS, 'rel'.toJS, 'noopener'.toJS);

      final style = anchor.getProperty<JSObject>('style'.toJS);
      style.setProperty('display'.toJS, 'none'.toJS);

      final body = _document.getProperty<JSObject?>('body'.toJS);
      body?.callMethod<JSAny?>('appendChild'.toJS, anchor);
      anchor.callMethod<JSAny?>('click'.toJS);
      scheduledRevoke = true;
      Timer(const Duration(seconds: 1), () {
        _urlApi.callMethod<JSAny?>('revokeObjectURL'.toJS, objectUrl.toJS);
      });
      return FileSaveResult(fileName: safeName, downloadedInBrowser: true);
    } catch (_) {
      throw const FileTransferException(
        code: 'save_failed',
        message:
            'O navegador não permitiu baixar o arquivo. Use o botão "Copiar" como alternativa.',
      );
    } finally {
      anchor?.callMethod<JSAny?>('remove'.toJS);
      if (!scheduledRevoke) {
        _urlApi.callMethod<JSAny?>('revokeObjectURL'.toJS, objectUrl.toJS);
      }
    }
  }

  @override
  Future<PickedFilePayload?> pickFile({
    required List<String> allowedExtensions,
    required int maxBytes,
  }) async {
    final completer = Completer<PickedFilePayload?>();
    final input = _document.callMethod<JSObject>(
      'createElement'.toJS,
      'input'.toJS,
    );
    input.setProperty('type'.toJS, 'file'.toJS);
    final accept = allowedExtensions
        .map(normalizeExtension)
        .where((e) => e.isNotEmpty)
        .join(',');
    if (accept.isNotEmpty) {
      input.setProperty('accept'.toJS, accept.toJS);
    }
    final style = input.getProperty<JSObject>('style'.toJS);
    style.setProperty('display'.toJS, 'none'.toJS);

    final body = _document.getProperty<JSObject?>('body'.toJS);
    body?.callMethod<JSAny?>('appendChild'.toJS, input);

    late final JSFunction onChange;
    late final JSFunction onCancel;
    var cleaned = false;

    void cleanup() {
      if (cleaned) return;
      cleaned = true;
      input.callMethod<JSAny?>(
        'removeEventListener'.toJS,
        'change'.toJS,
        onChange,
      );
      input.callMethod<JSAny?>(
        'removeEventListener'.toJS,
        'cancel'.toJS,
        onCancel,
      );
      input.callMethod<JSAny?>('remove'.toJS);
    }

    Future<void> handleChange() async {
      if (completer.isCompleted) return;
      try {
        final files = input.getProperty<JSObject?>('files'.toJS);
        final length =
            (files?.getProperty<JSNumber?>('length'.toJS)?.toDartInt) ?? 0;
        if (files == null || length == 0) {
          completer.complete(null);
          return;
        }
        final file = files.callMethod<JSObject>('item'.toJS, 0.toJS);
        final rawName =
            file.getProperty<JSString?>('name'.toJS)?.toDart ?? 'arquivo';
        final safeName = sanitizeTransferFileName(rawName);
        validateFileExtension(safeName, allowedExtensions);

        final size = file.getProperty<JSNumber?>('size'.toJS)?.toDartInt ?? 0;
        validateFileSize(size, maxBytes);

        final arrayBuffer = await file
            .callMethod<JSPromise<JSArrayBuffer>>('arrayBuffer'.toJS)
            .toDart;
        final bytes = arrayBuffer.toDart.asUint8List();
        validateFileSize(bytes.length, maxBytes);

        final rawType = file.getProperty<JSString?>('type'.toJS)?.toDart;
        final mimeType = (rawType != null && rawType.trim().isNotEmpty)
            ? rawType.trim()
            : inferMimeTypeFromFileName(safeName);

        completer.complete(
          PickedFilePayload(
            fileName: safeName,
            bytes: Uint8List.fromList(bytes),
            mimeType: mimeType,
          ),
        );
      } on FileTransferException catch (error) {
        completer.completeError(error);
      } catch (_) {
        completer.completeError(
          const FileTransferException(
            code: 'read_failed',
            message: 'Não foi possível ler o arquivo selecionado no navegador.',
          ),
        );
      } finally {
        cleanup();
      }
    }

    void onChangeCallback(JSObject _) {
      unawaited(handleChange());
    }

    void onCancelCallback(JSObject _) {
      if (!completer.isCompleted) {
        completer.complete(null);
      }
      cleanup();
    }

    onChange = onChangeCallback.toJS;
    onCancel = onCancelCallback.toJS;

    input.callMethod<JSAny?>('addEventListener'.toJS, 'change'.toJS, onChange);
    input.callMethod<JSAny?>('addEventListener'.toJS, 'cancel'.toJS, onCancel);
    try {
      input.callMethod<JSAny?>('click'.toJS);
    } catch (_) {
      cleanup();
      throw const FileTransferException(
        code: 'picker_unavailable',
        message:
            'O navegador bloqueou a abertura do seletor de arquivos. '
            'Cole o conteúdo diretamente no campo de texto.',
      );
    }

    return completer.future;
  }
}

FileTransferDriver createDefaultFileTransferDriver() => WebFileTransferDriver();
