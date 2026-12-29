import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:granapaca/screens/receipts_export_screen.dart';
import 'package:granapaca/screens/settings_screen.dart';
import 'package:granapaca/state/app_state.dart';
import 'package:granapaca/state/preferences_store.dart';
import 'package:granapaca/storage/cache_storage.dart';
import 'package:granapaca/storage/encrypted_cache.dart';
import 'package:granapaca/storage/file_transfer_helper.dart';
import 'package:granapaca/storage/file_transfer_helper_io.dart';
import 'package:granapaca/storage/gpaca_backup_codec.dart';
import 'package:granapaca/theme/grana_theme.dart';
import 'package:material_ui/material_ui.dart';

bool _fontsLoadedForEvidence = false;

File? _findMaterialIconsFontFile() {
  final candidates = <Directory>[];
  final envRoot = Platform.environment['FLUTTER_ROOT']?.trim();
  if (envRoot != null && envRoot.isNotEmpty) {
    candidates.add(Directory(envRoot));
  }
  var cursor = File(Platform.resolvedExecutable).parent;
  for (var depth = 0; depth < 8; depth++) {
    candidates.add(cursor);
    final parent = cursor.parent;
    if (parent.path == cursor.path) break;
    cursor = parent;
  }
  const relDirs = [
    'bin/cache/artifacts/material_fonts',
    'cache/artifacts/material_fonts',
  ];
  for (final base in candidates) {
    for (final rel in relDirs) {
      final dir = Directory('${base.path}${Platform.pathSeparator}$rel');
      if (!dir.existsSync()) continue;
      for (final entity in dir.listSync()) {
        if (entity is File &&
            entity.uri.pathSegments.last.toLowerCase() ==
                'materialicons-regular.otf') {
          return entity;
        }
      }
    }
  }
  return null;
}

Future<void> _ensureRealFontsLoadedForEvidence() async {
  if (_fontsLoadedForEvidence) return;
  final evidenceDir = Platform.environment['GRANAPACA_EVIDENCE_DIR']?.trim();
  if (evidenceDir == null || evidenceDir.isEmpty) return;

  Future<void> loadFamily(String family, List<String> relativeAssets) async {
    final loader = FontLoader(family);
    var added = 0;
    for (final rel in relativeAssets) {
      final file = File(rel);
      if (!file.existsSync()) continue;
      final bytes = file.readAsBytesSync();
      loader.addFont(
        Future<ByteData>.value(
          ByteData.sublistView(Uint8List.fromList(bytes)),
        ),
      );
      added++;
    }
    if (added > 0) await loader.load();
  }

  await loadFamily('Outfit', const [
    'assets/fonts/Outfit-Medium.ttf',
    'assets/fonts/Outfit-SemiBold.ttf',
    'assets/fonts/Outfit-Bold.ttf',
    'assets/fonts/Outfit-ExtraBold.ttf',
  ]);
  await loadFamily('Nunito Sans', const [
    'assets/fonts/NunitoSans-Regular.ttf',
    'assets/fonts/NunitoSans-Medium.ttf',
    'assets/fonts/NunitoSans-SemiBold.ttf',
    'assets/fonts/NunitoSans-Bold.ttf',
  ]);
  await loadFamily('monospace', const [
    'assets/fonts/NunitoSans-Regular.ttf',
  ]);

  final iconFont = _findMaterialIconsFontFile();
  if (iconFont != null && iconFont.existsSync()) {
    final iconBytes = iconFont.readAsBytesSync();
    final iconLoader = FontLoader('MaterialIcons')
      ..addFont(
        Future<ByteData>.value(
          ByteData.sublistView(Uint8List.fromList(iconBytes)),
        ),
      );
    await iconLoader.load();
  }

  _fontsLoadedForEvidence = true;
}

Future<void> _captureEvidenceIfRequested(
  WidgetTester tester,
  GlobalKey boundaryKey,
  String fileName,
) async {
  final evidenceDir = Platform.environment['GRANAPACA_EVIDENCE_DIR']?.trim();
  if (evidenceDir == null || evidenceDir.isEmpty) return;

  await tester.pumpAndSettle();
  await tester.runAsync(() async {
    final boundary =
        boundaryKey.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2.0);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (byteData == null) return;
    final outDir = Directory(evidenceDir);
    if (!outDir.existsSync()) outDir.createSync(recursive: true);
    final outFile = File('${outDir.path}${Platform.pathSeparator}$fileName');
    await outFile.writeAsBytes(
      byteData.buffer.asUint8List(),
      flush: true,
    );
  });
}

class _FakeFileTransferDriver extends FileTransferDriver {
  final List<({String fileName, Uint8List bytes, String mimeType})> saved = [];
  PickedFilePayload? nextPick;
  FileTransferException? saveError;
  FileTransferException? pickError;
  List<String>? lastAllowedExtensions;
  int? lastMaxBytes;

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
    if (saveError != null) throw saveError!;
    saved.add((fileName: fileName, bytes: bytes, mimeType: mimeType));
    return FileSaveResult(
      fileName: fileName,
      savedPath: '/tmp/fake/$fileName',
    );
  }

  @override
  Future<PickedFilePayload?> pickFile({
    required List<String> allowedExtensions,
    required int maxBytes,
  }) async {
    lastAllowedExtensions = allowedExtensions;
    lastMaxBytes = maxBytes;
    if (pickError != null) throw pickError!;
    return nextPick;
  }
}

Future<AppState> _buildLocalState({
  ThemeMode themeMode = ThemeMode.light,
}) async {
  final state = AppState(
    preferencesStore: InMemoryPreferencesStore(themeMode: themeMode),
    encryptedCache: EncryptedCacheStore(
      storage: InMemoryCacheStorage(),
      keyStorage: InMemoryCacheStorage(),
    ),
  );
  await state.startLocalDeviceMode(
    initialBankName: 'Banco Horizonte',
    initialAccountName: 'Conta Principal',
    openingBalanceCents: 250000,
  );
  return state;
}

void main() {
  group('file_transfer_helper validation and IO driver', () {
    test('sanitizes traversal, control, reserved and long names and infers MIME types', () {
      expect(
        sanitizeTransferFileName('../../etc/passwd'),
        equals('passwd'),
      );
      expect(
        sanitizeTransferFileName(r'C:\fakepath\extrato:01.ofx'),
        equals('extrato_01.ofx'),
      );
      expect(sanitizeTransferFileName('..'), equals('granapaca-arquivo'));
      expect(sanitizeTransferFileName('.. .csv'), equals('csv'));
      expect(sanitizeTransferFileName('CON.csv'), equals('_CON.csv'));
      expect(sanitizeTransferFileName('file\x00name.ofx'), equals('file_name.ofx'));
      final longName = '${'a' * 200}.json';
      final sanitizedLong = sanitizeTransferFileName(longName);
      expect(sanitizedLong.length, equals(160));
      expect(sanitizedLong, endsWith('.json'));
      expect(
        inferMimeTypeFromFileName('transacoes.CSV'),
        equals('text/csv; charset=utf-8'),
      );
      expect(
        inferMimeTypeFromFileName('backup.gpaca'),
        equals('application/octet-stream'),
      );
      expect(
        inferMimeTypeFromFileName('relatorio.html'),
        equals('text/html; charset=utf-8'),
      );
    });

    test('validates allowed extensions, UTF-8/BOM and file sizes with pt-BR messages', () {
      expect(
        () => validateFileExtension('backup.GPACA', const ['.gpaca']),
        returnsNormally,
      );
      expect(
        () => validateFileExtension('malware.exe', const ['.gpaca']),
        throwsA(
          isA<FileTransferException>()
              .having((e) => e.code, 'code', 'invalid_extension')
              .having((e) => e.message, 'message', contains('.gpaca')),
        ),
      );
      expect(
        () => validateFileSize(0, 1024),
        throwsA(
          isA<FileTransferException>().having((e) => e.code, 'code', 'empty_file'),
        ),
      );
      expect(
        () => validateFileSize(10 * 1024 * 1024 + 1, 10 * 1024 * 1024),
        throwsA(
          isA<FileTransferException>()
              .having((e) => e.code, 'code', 'file_too_large')
              .having((e) => e.message, 'message', contains('bytes')),
        ),
      );
      final bomOnly = PickedFilePayload(
        fileName: 'bom.json',
        bytes: Uint8List.fromList(const [0xEF, 0xBB, 0xBF]),
      );
      expect(bomOnly.decodeUtf8(), isEmpty);
      final badUtf8 = PickedFilePayload(
        fileName: 'bad.json',
        bytes: Uint8List.fromList(const [0xFF, 0xFE, 0xFD]),
      );
      expect(
        () => badUtf8.decodeUtf8(),
        throwsA(
          isA<FileTransferException>().having(
            (e) => e.code,
            'code',
            'invalid_encoding',
          ),
        ),
      );
    });

    test('IoFileTransferDriver saves unique files and reads validated files', () async {
      final tempDir = await Directory.systemTemp.createTemp('gpaca_io_test_');
      addTearDown(() async {
        if (tempDir.existsSync()) {
          await tempDir.delete(recursive: true);
        }
      });

      final driver = IoFileTransferDriver(
        outputDirectoryProvider: () => tempDir,
      );

      final first = await driver.saveBytes(
        fileName: 'extrato.csv',
        bytes: Uint8List.fromList(utf8.encode('a,b\n1,2')),
        mimeType: 'text/csv; charset=utf-8',
      );
      final second = await driver.saveBytes(
        fileName: 'extrato.csv',
        bytes: Uint8List.fromList(utf8.encode('a,b\n3,4')),
        mimeType: 'text/csv; charset=utf-8',
      );
      expect(first.fileName, equals('extrato.csv'));
      expect(second.fileName, equals('extrato-2.csv'));
      expect(File(first.savedPath!).readAsStringSync(), equals('a,b\n1,2'));

      final loaded = await driver.readValidatedFile(
        second.savedPath!,
        allowedExtensions: const ['.csv'],
        maxBytes: 1024,
      );
      expect(loaded.decodeUtf8(), equals('a,b\n3,4'));

      await expectLater(
        () => driver.readValidatedFile(
          second.savedPath!,
          allowedExtensions: const ['.csv'],
          maxBytes: 3,
        ),
        throwsA(
          isA<FileTransferException>().having(
            (e) => e.code,
            'code',
            'file_too_large',
          ),
        ),
      );

      await expectLater(
        () => driver.readValidatedFile(
          tempDir.path,
          allowedExtensions: const ['.csv'],
          maxBytes: 1024,
        ),
        throwsA(isA<FileTransferException>()),
      );
    });

    test('IoFileTransferDriver refuses silent systemTemp fallback and applies POSIX 0600', () async {
      final emptyHome = await Directory.systemTemp.createTemp('gpaca_empty_home_');
      final downloadsHome = await Directory.systemTemp.createTemp('gpaca_dl_home_');
      final downloadsDir = Directory(
        '${downloadsHome.path}${Platform.pathSeparator}Downloads',
      )..createSync(recursive: true);
      addTearDown(() async {
        if (emptyHome.existsSync()) await emptyHome.delete(recursive: true);
        if (downloadsHome.existsSync()) await downloadsHome.delete(recursive: true);
      });

      final uniqueName = 'gpaca-no-tmp-${DateTime.now().microsecondsSinceEpoch}.csv';
      final leakedTmp = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}$uniqueName',
      );
      expect(leakedTmp.existsSync(), isFalse);

      final noEnvDriver = IoFileTransferDriver(
        environment: const {},
        isMobilePlatform: () => false,
      );
      await expectLater(
        () => noEnvDriver.saveBytes(
          fileName: uniqueName,
          bytes: Uint8List.fromList(utf8.encode('a,b\n1,2')),
          mimeType: 'text/csv; charset=utf-8',
        ),
        throwsA(
          isA<FileTransferException>()
              .having((e) => e.code, 'code', 'save_unavailable')
              .having((e) => e.message, 'message', contains('pasta privada')),
        ),
      );
      expect(leakedTmp.existsSync(), isFalse);

      final noDownloadsDriver = IoFileTransferDriver(
        environment: {
          'HOME': emptyHome.path,
          'USERPROFILE': emptyHome.path,
        },
        isMobilePlatform: () => false,
      );
      await expectLater(
        () => noDownloadsDriver.saveBytes(
          fileName: uniqueName,
          bytes: Uint8List.fromList(utf8.encode('a,b\n1,2')),
          mimeType: 'text/csv; charset=utf-8',
        ),
        throwsA(
          isA<FileTransferException>().having(
            (e) => e.code,
            'code',
            'save_unavailable',
          ),
        ),
      );
      expect(leakedTmp.existsSync(), isFalse);

      final homeDriver = IoFileTransferDriver(
        environment: {
          'HOME': downloadsHome.path,
          'USERPROFILE': downloadsHome.path,
        },
        isMobilePlatform: () => false,
      );
      final saved = await homeDriver.saveBytes(
        fileName: 'relatorio-privado.html',
        bytes: Uint8List.fromList(utf8.encode('<html></html>')),
        mimeType: 'text/html; charset=utf-8',
      );
      expect(saved.savedPath, isNotNull);
      expect(File(saved.savedPath!).parent.path, equals(downloadsDir.path));
      if (!Platform.isWindows) {
        final perms = File(saved.savedPath!).statSync().mode & 0x1FF;
        expect(perms, equals(0x180));
      }
    });
  });

  group('Issue #124 — Native file export/import dialogs', () {
    late _FakeFileTransferDriver fakeDriver;

    setUp(() {
      fakeDriver = _FakeFileTransferDriver();
      debugSetFileTransferDriver(fakeDriver);
    });

    tearDown(() {
      debugSetFileTransferDriver(null);
    });

    testWidgets(
      'SettingsScreen .gpaca export downloads file and restore picks valid or rejects invalid file',
      (tester) async {
        await tester.runAsync(_ensureRealFontsLoadedForEvidence);
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final state = await _buildLocalState(themeMode: ThemeMode.light);
        addTearDown(state.dispose);

        final boundaryKey = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: boundaryKey,
            child: AppScope(
              state: state,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: granaLightTheme(),
                home: const Scaffold(body: SettingsScreen()),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final exportTrigger = find.byKey(const Key('settings_export_gpaca_button'));
        await tester.scrollUntilVisible(
          exportTrigger,
          240,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(exportTrigger);
        await tester.pumpAndSettle();
        await tester.tap(exportTrigger);
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('gpaca_export_passphrase_field')),
          'senha-segura-123',
        );
        await tester.tap(find.byKey(const Key('gpaca_export_confirm_button')));
        await tester.pumpAndSettle();

        final downloadBtn = find.byKey(const Key('gpaca_download_file_button'));
        expect(downloadBtn, findsOneWidget);
        await tester.tap(downloadBtn);
        await tester.pumpAndSettle();

        expect(fakeDriver.saved, hasLength(1));
        expect(fakeDriver.saved.single.fileName, endsWith('.gpaca'));
        final savedArmored = utf8.decode(fakeDriver.saved.single.bytes);
        expect(savedArmored, startsWith(GpacaBackupCodec.armorPrefix));

        await _captureEvidenceIfRequested(
          tester,
          boundaryKey,
          '01_gpaca_export_dialog_light.png',
        );

        await tester.tap(find.text('Fechar'));
        await tester.pumpAndSettle();
        ScaffoldMessenger.of(
          tester.element(find.byKey(const Key('settings_restore_gpaca_button'))),
        ).clearSnackBars();
        await tester.pumpAndSettle();

        final restoreTrigger = find.byKey(const Key('settings_restore_gpaca_button'));
        await tester.ensureVisible(restoreTrigger);
        await tester.tap(restoreTrigger);
        await tester.pumpAndSettle();

        fakeDriver.nextPick = PickedFilePayload(
          fileName: 'errado.txt',
          bytes: Uint8List.fromList(utf8.encode('conteudo')),
        );
        await tester.tap(find.byKey(const Key('gpaca_pick_file_button')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('gpaca_restore_error_text')),
          findsOneWidget,
        );

        fakeDriver.nextPick = PickedFilePayload(
          fileName: 'cofre-2026.gpaca',
          bytes: Uint8List.fromList(utf8.encode(savedArmored)),
        );
        await tester.tap(find.byKey(const Key('gpaca_pick_file_button')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('gpaca_selected_file_label')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('gpaca_restore_error_text')),
          findsNothing,
        );
        expect(fakeDriver.lastAllowedExtensions, equals(const ['.gpaca']));
        expect(fakeDriver.lastMaxBytes, equals(maxGpacaBackupBytes));

        await _captureEvidenceIfRequested(
          tester,
          boundaryKey,
          '02_gpaca_restore_dialog_light.png',
        );

        fakeDriver.nextPick = PickedFilePayload(
          fileName: 'bom.gpaca',
          bytes: Uint8List.fromList(const [0xEF, 0xBB, 0xBF]),
        );
        await tester.tap(find.byKey(const Key('gpaca_pick_file_button')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('gpaca_selected_file_label')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('gpaca_restore_error_text')),
          findsOneWidget,
        );
        final payloadField = tester.widget<TextField>(
          find.byKey(const Key('gpaca_restore_payload_field')),
        );
        expect(payloadField.controller!.text, isEmpty);

        await tester.tap(find.text('Cancelar'));
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'ReceiptsExportScreen downloads CSV/JSON, imports OFX file (Latin-1), restores JSON file, and has zero overflow at 2.0x (#117)',
      (tester) async {
        await tester.runAsync(_ensureRealFontsLoadedForEvidence);
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final state = await _buildLocalState(themeMode: ThemeMode.light);
        addTearDown(state.dispose);

        final scale2xKey = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: scale2xKey,
            child: AppScope(
              state: state,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: granaLightTheme(),
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: const TextScaler.linear(2.0),
                  ),
                  child: child!,
                ),
                home: const ReceiptsExportScreen(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final irpfHtmlBtn = find.byKey(const Key('irpf_export_html_button'));
        await tester.scrollUntilVisible(
          irpfHtmlBtn,
          240,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(irpfHtmlBtn);
        await tester.pumpAndSettle();
        await tester.tap(irpfHtmlBtn);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final downloadBtn = find.byKey(const Key('export_download_button'));
        await tester.scrollUntilVisible(
          downloadBtn,
          240,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(downloadBtn);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          tester.getSize(downloadBtn).height,
          greaterThanOrEqualTo(GranaSpacing.alvoDeToque),
        );

        await tester.tap(downloadBtn);
        await tester.pumpAndSettle();
        expect(fakeDriver.saved, hasLength(1));
        expect(fakeDriver.saved.single.fileName, endsWith('.html'));

        await _captureEvidenceIfRequested(
          tester,
          scale2xKey,
          '03_receipts_export_preview_2x.png',
        );

        final csvBtn = find.byKey(const Key('export_csv_button'));
        await tester.scrollUntilVisible(
          csvBtn,
          240,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(csvBtn);
        await tester.pumpAndSettle();
        await tester.tap(csvBtn);
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          downloadBtn,
          240,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(downloadBtn);
        await tester.pumpAndSettle();
        await tester.tap(downloadBtn);
        await tester.pumpAndSettle();
        expect(fakeDriver.saved, hasLength(2));
        expect(fakeDriver.saved.last.fileName, endsWith('.csv'));

        final jsonBtn = find.byKey(const Key('export_json_button'));
        await tester.scrollUntilVisible(
          jsonBtn,
          -240,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(jsonBtn);
        await tester.pumpAndSettle();
        await tester.tap(jsonBtn);
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          downloadBtn,
          240,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(downloadBtn);
        await tester.pumpAndSettle();
        await tester.tap(downloadBtn);
        await tester.pumpAndSettle();
        expect(fakeDriver.saved, hasLength(3));
        expect(fakeDriver.saved.last.fileName, endsWith('.json'));
        final savedBackupBytes = fakeDriver.saved.last.bytes;

        final darkKey = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: darkKey,
            child: AppScope(
              state: state,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: granaDarkTheme(),
                home: const ReceiptsExportScreen(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final importBtn = find.byKey(const Key('import_statement_button'));
        await tester.scrollUntilVisible(
          importBtn,
          240,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(importBtn);
        await tester.pumpAndSettle();
        await tester.tap(importBtn);
        await tester.pumpAndSettle();

        final ofxLatin1 = latin1.encode(
          '<OFX><BANKMSGSRSV1><STMTTRNRS><STMTRS><BANKTRANLIST>'
          '<STMTTRN><TRNTYPE>DEBIT<DTPOSTED>20260327'
          '<TRNAMT>-42.50<MEMO>Café Central São Paulo</STMTTRN>'
          '</BANKTRANLIST></STMTRS></STMTTRNRS></BANKMSGSRSV1></OFX>',
        );
        fakeDriver.nextPick = PickedFilePayload(
          fileName: 'extrato-marco.ofx',
          bytes: Uint8List.fromList(ofxLatin1),
        );
        await tester.tap(
          find.byKey(const Key('import_statement_pick_file_button')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('import_statement_selected_file_label')),
          findsOneWidget,
        );
        expect(
          find.text('1 transação(ões) pronta(s) para importar:'),
          findsOneWidget,
        );
        final confirmImportBtn = tester.widget<FilledButton>(
          find.byKey(const Key('import_statement_confirm_button')),
        );
        expect(confirmImportBtn.onPressed, isNotNull);
        expect(
          fakeDriver.lastAllowedExtensions,
          equals(const ['.ofx', '.csv', '.txt']),
        );
        expect(fakeDriver.lastMaxBytes, equals(maxStatementFileBytes));

        await _captureEvidenceIfRequested(
          tester,
          darkKey,
          '04_statement_import_dialog_dark.png',
        );

        await tester.tap(find.text('Cancelar'));
        await tester.pumpAndSettle();

        final restoreBtn = find.byKey(const Key('restore_json_backup_button'));
        await tester.ensureVisible(restoreBtn);
        await tester.pumpAndSettle();
        await tester.tap(restoreBtn);
        await tester.pumpAndSettle();

        fakeDriver.pickError = const FileTransferException(
          code: 'file_too_large',
          message: 'O arquivo excede o limite de 10,0 MB (selecionado: 12,0 MB).',
        );
        await tester.tap(
          find.byKey(const Key('restore_backup_pick_file_button')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('restore_backup_error_text')),
          findsOneWidget,
        );
        expect(find.textContaining('10,0 MB'), findsOneWidget);

        fakeDriver.pickError = null;
        fakeDriver.nextPick = PickedFilePayload(
          fileName: 'backup-valido.json',
          bytes: savedBackupBytes,
        );
        await tester.tap(
          find.byKey(const Key('restore_backup_pick_file_button')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('restore_backup_selected_file_label')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('restore_backup_error_text')),
          findsNothing,
        );
        expect(fakeDriver.lastAllowedExtensions, equals(const ['.json']));
        expect(fakeDriver.lastMaxBytes, equals(maxStatementFileBytes));

        await tester.tap(find.text('Cancelar'));
        await tester.pumpAndSettle();
      },
    );
  });

  group('Issue #188 — Mobile scoped storage & document picker channel', () {
    const channel = MethodChannel(nativeFileTransferChannelName);

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('supportsNativePick is true on mobile and pickFile handles pick, cancel, validation, size limit, and errors', () async {
      final driver = IoFileTransferDriver(
        nativeChannel: channel,
        isMobilePlatform: () => true,
      );
      expect(driver.supportsNativePick, isTrue);
      expect(driver.supportsNativeSave, isTrue);

      Map<Object?, Object?>? lastArgs;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        expect(call.method, equals('pickFile'));
        lastArgs = call.arguments as Map<Object?, Object?>?;
        return <String, Object?>{
          'status': 'picked',
          'fileName': '../backups/meu-cofre.gpaca',
          'bytes': Uint8List.fromList(utf8.encode('GPACA')),
          'mimeType': 'application/octet-stream',
        };
      });

      final picked = await driver.pickFile(
        allowedExtensions: const ['.gpaca', '.csv', '.ofx', '.json'],
        maxBytes: 1024,
      );
      expect(picked, isNotNull);
      expect(picked!.fileName, equals('meu-cofre.gpaca'));
      expect(picked.decodeUtf8(), equals('GPACA'));
      expect(
        lastArgs?['allowedExtensions'],
        equals(const ['.gpaca', '.csv', '.ofx', '.json']),
      );
      expect(lastArgs?['maxBytes'], equals(1024));

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async {
        return <String, Object?>{'status': 'cancelled'};
      });
      expect(
        await driver.pickFile(
          allowedExtensions: const ['.csv'],
          maxBytes: 1024,
        ),
        isNull,
      );

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async {
        return null;
      });
      expect(
        await driver.pickFile(
          allowedExtensions: const ['.ofx'],
          maxBytes: 1024,
        ),
        isNull,
      );

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async {
        return <String, Object?>{
          'status': 'picked',
          'fileName': 'script.exe',
          'bytes': Uint8List.fromList(utf8.encode('x')),
        };
      });
      await expectLater(
        () => driver.pickFile(
          allowedExtensions: const ['.json'],
          maxBytes: 1024,
        ),
        throwsA(
          isA<FileTransferException>().having(
            (e) => e.code,
            'code',
            'invalid_extension',
          ),
        ),
      );

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async {
        return <String, Object?>{
          'status': 'file_too_large',
          'size': 2048,
        };
      });
      await expectLater(
        () => driver.pickFile(
          allowedExtensions: const ['.json'],
          maxBytes: 1024,
        ),
        throwsA(
          isA<FileTransferException>().having(
            (e) => e.code,
            'code',
            'file_too_large',
          ),
        ),
      );

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async {
        return <String, Object?>{
          'status': 'picked',
          'fileName': 'grande.csv',
          'bytes': Uint8List(200),
        };
      });
      await expectLater(
        () => driver.pickFile(
          allowedExtensions: const ['.csv'],
          maxBytes: 100,
        ),
        throwsA(
          isA<FileTransferException>().having(
            (e) => e.code,
            'code',
            'file_too_large',
          ),
        ),
      );

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async {
        throw PlatformException(
          code: 'permission_denied',
          message: 'Acesso ao arquivo negado.',
        );
      });
      await expectLater(
        () => driver.pickFile(
          allowedExtensions: const ['.gpaca'],
          maxBytes: 1024,
        ),
        throwsA(
          isA<FileTransferException>()
              .having((e) => e.code, 'code', 'permission_denied')
              .having((e) => e.message, 'message', 'Acesso ao arquivo negado.'),
        ),
      );

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async {
        throw MissingPluginException();
      });
      await expectLater(
        () => driver.pickFile(
          allowedExtensions: const ['.gpaca'],
          maxBytes: 1024,
        ),
        throwsA(
          isA<FileTransferException>().having(
            (e) => e.code,
            'code',
            'picker_unavailable',
          ),
        ),
      );
    });

    test('saveBytes delegates to scoped storage channel on mobile and handles cancel/errors', () async {
      final driver = IoFileTransferDriver(
        nativeChannel: channel,
        isMobilePlatform: () => true,
      );

      Map<Object?, Object?>? lastArgs;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        expect(call.method, equals('saveFile'));
        lastArgs = call.arguments as Map<Object?, Object?>?;
        return <String, Object?>{
          'status': 'saved',
          'fileName': 'extrato-2026.csv',
        };
      });

      final saved = await driver.saveBytes(
        fileName: '../../extrato:2026.csv',
        bytes: Uint8List.fromList(utf8.encode('data,valor\n2026-12-28,10.00')),
        mimeType: 'text/csv; charset=utf-8',
      );
      expect(saved.fileName, equals('extrato-2026.csv'));
      expect(saved.savedPath, isNull);
      expect(lastArgs?['fileName'], equals('extrato_2026.csv'));

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async {
        return <String, Object?>{'status': 'cancelled'};
      });
      await expectLater(
        () => driver.saveBytes(
          fileName: 'extrato.csv',
          bytes: Uint8List.fromList(utf8.encode('a,b')),
          mimeType: 'text/csv; charset=utf-8',
        ),
        throwsA(
          isA<FileTransferException>().having(
            (e) => e.code,
            'code',
            'save_cancelled',
          ),
        ),
      );

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async {
        return <String, Object?>{
          'status': 'permission_denied',
          'message': 'Sem permissão para gravar.',
        };
      });
      await expectLater(
        () => driver.saveBytes(
          fileName: 'extrato.csv',
          bytes: Uint8List.fromList(utf8.encode('a,b')),
          mimeType: 'text/csv; charset=utf-8',
        ),
        throwsA(
          isA<FileTransferException>()
              .having((e) => e.code, 'code', 'permission_denied')
              .having((e) => e.message, 'message', 'Sem permissão para gravar.'),
        ),
      );

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async {
        throw MissingPluginException();
      });
      await expectLater(
        () => driver.saveBytes(
          fileName: 'extrato.csv',
          bytes: Uint8List.fromList(utf8.encode('a,b')),
          mimeType: 'text/csv; charset=utf-8',
        ),
        throwsA(
          isA<FileTransferException>().having(
            (e) => e.code,
            'code',
            'save_unavailable',
          ),
        ),
      );

      await expectLater(
        () => driver.saveBytes(
          fileName: 'extrato.csv',
          bytes: Uint8List(0),
          mimeType: 'text/csv; charset=utf-8',
        ),
        throwsA(
          isA<FileTransferException>().having(
            (e) => e.code,
            'code',
            'empty_file',
          ),
        ),
      );

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async {
        return <String, Object?>{'status': 'file_not_found'};
      });
      await expectLater(
        () => driver.pickFile(
          allowedExtensions: const ['.csv'],
          maxBytes: 1024,
        ),
        throwsA(
          isA<FileTransferException>().having(
            (e) => e.code,
            'code',
            'file_not_found',
          ),
        ),
      );

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async {
        return <String, Object?>{
          'status': 'picked',
          'fileName': 'vazio.csv',
          'bytes': Uint8List(0),
        };
      });
      await expectLater(
        () => driver.pickFile(
          allowedExtensions: const ['.csv'],
          maxBytes: 1024,
        ),
        throwsA(
          isA<FileTransferException>().having(
            (e) => e.code,
            'code',
            'empty_file',
          ),
        ),
      );

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async => null);
      await expectLater(
        () => driver.saveBytes(
          fileName: 'extrato.csv',
          bytes: Uint8List.fromList(utf8.encode('a,b')),
          mimeType: 'text/csv; charset=utf-8',
        ),
        throwsA(
          isA<FileTransferException>().having(
            (e) => e.code,
            'code',
            'save_cancelled',
          ),
        ),
      );

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async {
        return <String, Object?>{'status': 'save_unavailable'};
      });
      await expectLater(
        () => driver.saveBytes(
          fileName: 'extrato.csv',
          bytes: Uint8List.fromList(utf8.encode('a,b')),
          mimeType: 'text/csv; charset=utf-8',
        ),
        throwsA(
          isA<FileTransferException>().having(
            (e) => e.code,
            'code',
            'save_unavailable',
          ),
        ),
      );

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async {
        throw PlatformException(code: 'save_cancelled');
      });
      await expectLater(
        () => driver.saveBytes(
          fileName: 'extrato.csv',
          bytes: Uint8List.fromList(utf8.encode('a,b')),
          mimeType: 'text/csv; charset=utf-8',
        ),
        throwsA(
          isA<FileTransferException>().having(
            (e) => e.code,
            'code',
            'save_cancelled',
          ),
        ),
      );

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async {
        throw PlatformException(
          code: 'permission_denied',
          message: 'Pasta protegida.',
        );
      });
      await expectLater(
        () => driver.saveBytes(
          fileName: 'extrato.csv',
          bytes: Uint8List.fromList(utf8.encode('a,b')),
          mimeType: 'text/csv; charset=utf-8',
        ),
        throwsA(
          isA<FileTransferException>()
              .having((e) => e.code, 'code', 'permission_denied')
              .having((e) => e.message, 'message', 'Pasta protegida.'),
        ),
      );

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async {
        throw PlatformException(
          code: 'save_failed',
          message: 'Espaço insuficiente.',
        );
      });
      await expectLater(
        () => driver.saveBytes(
          fileName: 'extrato.csv',
          bytes: Uint8List.fromList(utf8.encode('a,b')),
          mimeType: 'text/csv; charset=utf-8',
        ),
        throwsA(
          isA<FileTransferException>()
              .having((e) => e.code, 'code', 'save_failed')
              .having((e) => e.message, 'message', 'Espaço insuficiente.'),
        ),
      );
    });
  });
}
