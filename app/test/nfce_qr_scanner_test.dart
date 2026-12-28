import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:granapaca/screens/receipts_export_screen.dart';
import 'package:granapaca/state/app_state.dart';
import 'package:granapaca/state/preferences_store.dart';
import 'package:granapaca/storage/cache_storage.dart';
import 'package:granapaca/storage/encrypted_cache.dart';
import 'package:granapaca/theme/grana_theme.dart';
import 'package:granapaca/widgets/nfce_qr_scanner.dart';
import 'package:granapaca/widgets/nfce_qr_scanner_io.dart';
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

class _FakeNfceQrScanner extends NfceQrScanner {
  _FakeNfceQrScanner({
    required this.supported,
    required this.result,
  });

  final bool supported;
  NfceQrScanResult result;

  @override
  bool get isSupported => supported;

  @override
  String get unsupportedReason =>
      'Scanner indisponível neste dispositivo. Cole o link manualmente.';

  @override
  Future<NfceQrScanResult> scan(BuildContext context) async => result;
}

Future<AppState> _buildLocalState({ThemeMode themeMode = ThemeMode.light}) async {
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
    openingBalanceCents: 120000,
  );
  return state;
}

void main() {
  group('validateAndNormalizeScannedNfce', () {
    test('accepts SEFAZ URL, NFC-e XML and 44-digit access key', () {
      const sefazUrl =
          'https://app.sefaz.es.gov.br/ConsultaNFCe/qrcode.aspx?p=32260300000000000000650010000001231000000123|2|1|1|ABC';
      expect(validateAndNormalizeScannedNfce(sefazUrl), equals(sefazUrl));
      expect(
        validateAndNormalizeScannedNfce('3226 0300 0000 0000 0000 6500 1000 0001 2310 0000 0123'),
        equals('32260300000000000000650010000001231000000123'),
      );
      expect(
        validateAndNormalizeScannedNfce('<NFe><infNFe/></NFe>'),
        equals('<NFe><infNFe/></NFe>'),
      );
    });

    test('rejects unsafe schemes, DTD/ENTITY/non-NFC-e XML, arbitrary URLs and oversized strings', () {
      expect(validateAndNormalizeScannedNfce('javascript:alert(1)'), isNull);
      expect(validateAndNormalizeScannedNfce('JAVASCRIPT:alert(1)'), isNull);
      expect(validateAndNormalizeScannedNfce('vbscript:msgbox(1)'), isNull);
      expect(validateAndNormalizeScannedNfce('data:text/html,hi'), isNull);
      expect(validateAndNormalizeScannedNfce('file:///etc/passwd'), isNull);
      expect(
        validateAndNormalizeScannedNfce('<!DOCTYPE foo><NFe/>'),
        isNull,
      );
      expect(
        validateAndNormalizeScannedNfce('<!ENTITY xxe "boom"><NFe/>'),
        isNull,
      );
      expect(
        validateAndNormalizeScannedNfce('<!ATTLIST foo bar CDATA #IMPLIED><NFe/>'),
        isNull,
      );
      expect(
        validateAndNormalizeScannedNfce('<script>alert(1)</script>'),
        isNull,
      );
      expect(
        validateAndNormalizeScannedNfce('https://example.invalid/menu'),
        isNull,
      );
      expect(
        validateAndNormalizeScannedNfce(
          'https://user:pass@app.sefaz.es.gov.br/qrcode?p=32260300000000000000650010000001231000000123',
        ),
        isNull,
      );
      expect(
        validateAndNormalizeScannedNfce('a' * (maxScannedNfceLength + 1)),
        isNull,
      );
      expect(validateAndNormalizeScannedNfce('   '), isNull);
      expect(validateAndNormalizeScannedNfce('texto livre'), isNull);
    });
  });

  group('Issue #139 — ReceiptsExportScreen QR scanner integration', () {
    tearDown(() {
      registerNfceQrScanner(null);
    });

    testWidgets(
      'handles unsupported fallback, permission denied, cancel, unsafe payload, and valid scan auto-parse',
      (tester) async {
        await tester.runAsync(_ensureRealFontsLoadedForEvidence);
        tester.view.physicalSize = const Size(390, 844);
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
                home: const ReceiptsExportScreen(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final scanBtn = find.byKey(const Key('nfce_scan_qr_button'));
        await tester.scrollUntilVisible(
          scanBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(scanBtn);
        await tester.pumpAndSettle();
        expect(
          tester.getSize(scanBtn).height,
          greaterThanOrEqualTo(GranaSpacing.alvoDeToque),
        );

        await tester.tap(scanBtn);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('nfce_qr_scanner_notice')),
          findsOneWidget,
        );
        expect(find.textContaining('cole no campo acima'), findsOneWidget);

        await _captureEvidenceIfRequested(
          tester,
          boundaryKey,
          '01_nfce_qr_fallback_light.png',
        );

        final fake = _FakeNfceQrScanner(
          supported: true,
          result: const NfceQrScanResult(
            status: NfceQrScanStatus.permissionDenied,
            message: 'Permissão de câmera negada.',
          ),
        );
        registerNfceQrScanner(fake);
        await tester.tap(scanBtn);
        await tester.pumpAndSettle();
        expect(find.text('Permissão de câmera negada.'), findsOneWidget);

        fake.result = const NfceQrScanResult(status: NfceQrScanStatus.cancelled);
        await tester.tap(scanBtn);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('nfce_error_text')), findsNothing);

        fake.result = const NfceQrScanResult(
          status: NfceQrScanStatus.scanned,
          rawValue: 'javascript:alert(1)',
        );
        await tester.tap(scanBtn);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('nfce_error_text')), findsOneWidget);

        const validQrUrl =
            'https://app.sefaz.es.gov.br/ConsultaNFCe/qrcode.aspx?p=32260300000000000000650010000001231000000123|2|1|1|ABC';
        fake.result = const NfceQrScanResult(
          status: NfceQrScanStatus.scanned,
          rawValue: validQrUrl,
        );
        await tester.tap(scanBtn);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('nfce_preview_card')), findsNothing);
        expect(find.textContaining('Confirme o consentimento'), findsOneWidget);

        state.acceptReceiptConsent();
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          scanBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(scanBtn);
        await tester.pumpAndSettle();
        await tester.tap(scanBtn);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('nfce_preview_card')), findsOneWidget);

        final dark2xKey = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: dark2xKey,
            child: AppScope(
              state: state,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: granaDarkTheme(),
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
        final scanBtn2x = find.byKey(const Key('nfce_scan_qr_button'));
        await tester.scrollUntilVisible(
          scanBtn2x,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(scanBtn2x);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          tester.getSize(scanBtn2x).height,
          greaterThanOrEqualTo(GranaSpacing.alvoDeToque),
        );

        await _captureEvidenceIfRequested(
          tester,
          dark2xKey,
          '02_nfce_qr_dark_2x.png',
        );
      },
    );
  });

  group('Issue #187 — NativeNfceQrScanner', () {
    const channel = MethodChannel(nfceQrScannerChannelName);

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      registerNfceQrScanner(null);
    });

    Future<BuildContext> pumpHost(WidgetTester tester) async {
      late BuildContext captured;
      await tester.pumpWidget(
        MaterialApp(
          theme: granaLightTheme(),
          home: Builder(
            builder: (context) {
              captured = context;
              return const Scaffold(body: SizedBox.shrink());
            },
          ),
        ),
      );
      return captured;
    }

    test('default scanner on IO is NativeNfceQrScanner and desktop falls back cleanly', () async {
      registerNfceQrScanner(null);
      expect(nfceQrScanner, isA<NativeNfceQrScanner>());
      expect(nfceQrScanner.isSupported, isFalse);
    });

    testWidgets('returns unsupported on desktop without invoking native channel', (tester) async {
      var invoked = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async {
        invoked = true;
        return null;
      });
      final context = await pumpHost(tester);
      final scanner = NativeNfceQrScanner(
        channel: channel,
        isMobilePlatform: () => false,
      );

      final result = await scanner.scan(context);
      expect(result.status, NfceQrScanStatus.unsupported);
      expect(result.message, contains('cole no campo acima'));
      expect(invoked, isFalse);
    });

    testWidgets('returns scanned payload normalized with GranaTokens colors sent', (tester) async {
      const sefazUrl =
          'https://app.sefaz.es.gov.br/ConsultaNFCe/qrcode.aspx?p=32260300000000000000650010000001231000000123|2|1|1|ABC';
      Map<Object?, Object?>? receivedArgs;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'scanQrCode') {
          receivedArgs = call.arguments as Map<Object?, Object?>?;
          return <String, Object?>{
            'status': 'scanned',
            'rawValue': '  $sefazUrl  ',
          };
        }
        return null;
      });

      final context = await pumpHost(tester);
      final tokens = Theme.of(context).extension<GranaTokens>()!;
      final scanner = NativeNfceQrScanner(
        channel: channel,
        isMobilePlatform: () => true,
      );

      final result = await scanner.scan(context);
      expect(result.status, NfceQrScanStatus.scanned);
      expect(result.isScanned, isTrue);
      expect(result.rawValue, equals(sefazUrl));
      expect(receivedArgs?['accentColor'], equals(tokens.accentPillEnd.toARGB32()));
      expect(receivedArgs?['frameColor'], equals(tokens.accentPillStart.toARGB32()));
    });

    testWidgets('rejects unsafe scanned payload and reports error', (tester) async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        return <String, Object?>{
          'status': 'scanned',
          'rawValue': 'javascript:alert(1)',
        };
      });

      final context = await pumpHost(tester);
      final scanner = NativeNfceQrScanner(
        channel: channel,
        isMobilePlatform: () => true,
      );

      final result = await scanner.scan(context);
      expect(result.status, NfceQrScanStatus.error);
      expect(result.isScanned, isFalse);
    });

    testWidgets('handles cancelled, permissionDenied, unsupported, and cancelActiveScan', (tester) async {
      final methodsCalled = <String>[];
      final pendingNative = Completer<Map<String, Object?>?>();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        methodsCalled.add(call.method);
        if (call.method == 'scanQrCode') {
          return pendingNative.future;
        }
        return null;
      });

      final context = await pumpHost(tester);
      final scanner = NativeNfceQrScanner(
        channel: channel,
        isMobilePlatform: () => true,
      );

      final scanFuture = scanner.scan(context);
      await tester.pump();
      scanner.cancelActiveScan();
      final cancelledResult = await scanFuture;
      await tester.pump();
      expect(cancelledResult.status, NfceQrScanStatus.cancelled);
      expect(methodsCalled, contains('cancelScan'));
      pendingNative.complete(<String, Object?>{'status': 'scanned', 'rawValue': '32260300000000000000650010000001231000000123'});
      await tester.pump();

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async {
        return <String, Object?>{
          'status': 'permission_denied',
          'message': 'Permissão negada pelo sistema.',
        };
      });
      final deniedResult = await scanner.scan(context);
      expect(deniedResult.status, NfceQrScanStatus.permissionDenied);
      expect(deniedResult.message, equals('Permissão negada pelo sistema.'));

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async {
        throw PlatformException(
          code: 'permission_denied',
          message: 'Acesso à câmera bloqueado.',
        );
      });
      final deniedExceptionResult = await scanner.scan(context);
      expect(deniedExceptionResult.status, NfceQrScanStatus.permissionDenied);
      expect(deniedExceptionResult.message, equals('Acesso à câmera bloqueado.'));

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async {
        throw MissingPluginException();
      });
      final unsupportedResult = await scanner.scan(context);
      expect(unsupportedResult.status, NfceQrScanStatus.unsupported);

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async {
        return <String, Object?>{'status': 'cancelled'};
      });
      final explicitCancel = await scanner.scan(context);
      expect(explicitCancel.status, NfceQrScanStatus.cancelled);
    });

    testWidgets('uses scheme primary contrast colors in highContrastDark and cancels prior scan on re-entry', (tester) async {
      Map<Object?, Object?>? receivedArgs;
      final firstCompleter = Completer<Map<String, Object?>?>();
      var callCount = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'scanQrCode') {
          callCount++;
          receivedArgs = call.arguments as Map<Object?, Object?>?;
          if (callCount == 1) {
            return firstCompleter.future;
          }
          return <String, Object?>{'status': 'cancelled'};
        }
        return null;
      });

      late BuildContext hcContext;
      await tester.pumpWidget(
        MaterialApp(
          theme: granaDarkTheme(highContrast: true),
          home: Builder(
            builder: (context) {
              hcContext = context;
              return const Scaffold(body: SizedBox.shrink());
            },
          ),
        ),
      );
      final scheme = Theme.of(hcContext).colorScheme;
      final scanner = NativeNfceQrScanner(
        channel: channel,
        isMobilePlatform: () => true,
      );

      final firstFuture = scanner.scan(hcContext);
      await tester.pump();
      expect(receivedArgs?['accentColor'], equals(scheme.primary.toARGB32()));
      expect(receivedArgs?['onAccentColor'], equals(scheme.onPrimary.toARGB32()));
      expect(receivedArgs?['frameColor'], equals(scheme.primary.toARGB32()));

      final secondFuture = scanner.scan(hcContext);
      final firstResult = await firstFuture;
      final secondResult = await secondFuture;
      firstCompleter.complete(const <String, Object?>{'status': 'cancelled'});
      await tester.pump();
      expect(firstResult.status, NfceQrScanStatus.cancelled);
      expect(secondResult.status, NfceQrScanStatus.cancelled);
    });
  });
}
