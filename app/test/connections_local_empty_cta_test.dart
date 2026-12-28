import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:granapaca/finance/model.dart';
import 'package:granapaca/screens/connections_screen.dart';
import 'package:granapaca/screens/receipts_export_screen.dart';
import 'package:granapaca/state/app_state.dart';
import 'package:granapaca/state/preferences_store.dart';
import 'package:granapaca/storage/cache_storage.dart';
import 'package:granapaca/storage/encrypted_cache.dart';
import 'package:granapaca/theme/grana_theme.dart';

bool _fontsLoadedForEvidence = false;

File? _findMaterialIconsFontFile() {
  final candidates = <Directory>[];
  final envRoot = Platform.environment['FLUTTER_ROOT']?.trim();
  if (envRoot != null && envRoot.isNotEmpty) {
    candidates.add(Directory(envRoot));
  }
  var cursor = File(Platform.resolvedExecutable).parent;
  for (var depth = 0; depth < 7; depth++) {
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
    if (added > 0) {
      await loader.load();
    }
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
    if (!outDir.existsSync()) {
      outDir.createSync(recursive: true);
    }
    final outFile = File('${outDir.path}${Platform.pathSeparator}$fileName');
    await outFile.writeAsBytes(
      byteData.buffer.asUint8List(),
      flush: true,
    );
  });
}

Future<void> _scrollAndEnsureVisible(
  WidgetTester tester,
  Finder finder, {
  double delta = 220,
}) async {
  await tester.scrollUntilVisible(
    finder,
    delta,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

void _expectTouchTargetAtLeast48(WidgetTester tester, Finder finder) {
  expect(finder, findsOneWidget);
  final size = tester.getSize(finder);
  expect(
    size.width,
    greaterThanOrEqualTo(GranaSpacing.alvoDeToque),
    reason: 'Expected width >= 48dp for $finder, got ${size.width}',
  );
  expect(
    size.height,
    greaterThanOrEqualTo(GranaSpacing.alvoDeToque),
    reason: 'Expected height >= 48dp for $finder, got ${size.height}',
  );
}

AppState _buildEmptyLocalState({ThemeMode themeMode = ThemeMode.light}) {
  return AppState(
    initialMode: AppMode.localDevice,
    dataset: Dataset(
      banks: const [],
      accounts: const [],
      transactions: const [],
      today: DateTime(2026, 4, 15),
    ),
    initialConnections: const [],
    preferencesStore: InMemoryPreferencesStore(themeMode: themeMode),
    encryptedCache: EncryptedCacheStore(
      storage: InMemoryCacheStorage(),
      keyStorage: InMemoryCacheStorage(),
    ),
  );
}

Future<AppState> _buildLocalStateWithAccount({
  ThemeMode themeMode = ThemeMode.light,
}) async {
  final state = AppState(
    preferencesStore: InMemoryPreferencesStore(themeMode: themeMode),
    encryptedCache: EncryptedCacheStore(
      storage: InMemoryCacheStorage(),
      keyStorage: InMemoryCacheStorage(),
    ),
  );
  await state.startLocalDeviceMode();
  return state;
}

void main() {
  group('Issue #126 — Local empty state CTAs in ConnectionsScreen', () {
    testWidgets(
      'displays clear CTAs for Adicionar conta local and Importar extrato CSV/OFX with >=48dp and Semantics when no local accounts exist',
      (tester) async {
        await tester.runAsync(_ensureRealFontsLoadedForEvidence);
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final semanticsHandle = tester.ensureSemantics();
        try {
          final state = _buildEmptyLocalState();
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
                  home: const ConnectionsScreen(),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          final emptyCard = find.byKey(
            const Key('connections_local_empty_cta_card'),
          );
          await _scrollAndEnsureVisible(tester, emptyCard);
          expect(emptyCard, findsOneWidget);
          expect(
            find.descendant(
              of: emptyCard,
              matching: find.text('Nenhuma conta cadastrada neste aparelho'),
            ),
            findsOneWidget,
          );

          final addBtn = find.byKey(
            const Key('connections_empty_add_local_account_button'),
          );
          final importBtn = find.byKey(
            const Key('connections_empty_import_statement_button'),
          );

          expect(
            find.descendant(
              of: addBtn,
              matching: find.text('Adicionar conta local'),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: importBtn,
              matching: find.text('Importar extrato CSV/OFX'),
            ),
            findsOneWidget,
          );

          _expectTouchTargetAtLeast48(tester, addBtn);
          _expectTouchTargetAtLeast48(tester, importBtn);

          final addSemantics = tester.getSemantics(addBtn);
          expect(addSemantics.label, contains('Adicionar conta local'));
          expect(addSemantics.hint, isNotEmpty);
          expect(
            addSemantics.getSemanticsData().flagsCollection.isButton,
            isTrue,
          );
          expect(
            addSemantics.getSemanticsData().hasAction(SemanticsAction.tap),
            isTrue,
          );

          final importSemantics = tester.getSemantics(importBtn);
          expect(importSemantics.label, contains('Importar extrato CSV/OFX'));
          expect(importSemantics.hint, isNotEmpty);
          expect(
            importSemantics.getSemanticsData().flagsCollection.isButton,
            isTrue,
          );
          expect(
            importSemantics.getSemanticsData().hasAction(SemanticsAction.tap),
            isTrue,
          );

          await _captureEvidenceIfRequested(
            tester,
            boundaryKey,
            '01_connections_local_empty_light.png',
          );

          await tester.tap(addBtn);
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('local_account_save_button')),
            findsOneWidget,
          );
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'Importar extrato CSV/OFX CTA navigates to ReceiptsExportScreen',
      (tester) async {
        final state = _buildEmptyLocalState();
        addTearDown(state.dispose);

        await tester.pumpWidget(
          AppScope(
            state: state,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: granaLightTheme(),
              home: const ConnectionsScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final importBtn = find.byKey(
          const Key('connections_empty_import_statement_button'),
        );
        await _scrollAndEnsureVisible(tester, importBtn);
        await tester.tap(importBtn);
        await tester.pumpAndSettle();

        expect(find.byType(ReceiptsExportScreen), findsOneWidget);
      },
    );

    testWidgets(
      'renders local empty CTAs cleanly when local wallet exists but Open Finance connections are empty',
      (tester) async {
        final state = await _buildLocalStateWithAccount();
        addTearDown(state.dispose);

        await tester.pumpWidget(
          AppScope(
            state: state,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: granaLightTheme(),
              home: const ConnectionsScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final emptyCard = find.byKey(
          const Key('connections_local_empty_cta_card'),
        );
        await _scrollAndEnsureVisible(tester, emptyCard);
        expect(emptyCard, findsOneWidget);
        expect(
          find.descendant(
            of: emptyCard,
            matching: find.text('Sem conexões Open Finance neste aparelho'),
          ),
          findsOneWidget,
        );
        _expectTouchTargetAtLeast48(
          tester,
          find.byKey(const Key('connections_empty_add_local_account_button')),
        );
        _expectTouchTargetAtLeast48(
          tester,
          find.byKey(const Key('connections_empty_import_statement_button')),
        );
      },
    );

    testWidgets(
      'renders with zero overflow at 2.0x text scale in dark mode on 360dp width',
      (tester) async {
        await tester.runAsync(_ensureRealFontsLoadedForEvidence);
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final state = _buildEmptyLocalState(themeMode: ThemeMode.dark);
        addTearDown(state.dispose);

        final boundaryKey = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: boundaryKey,
            child: AppScope(
              state: state,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: granaDarkTheme(),
                home: const MediaQuery(
                  data: MediaQueryData(
                    size: Size(360, 800),
                    textScaler: TextScaler.linear(2.0),
                  ),
                  child: ConnectionsScreen(),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final emptyCard = find.byKey(
          const Key('connections_local_empty_cta_card'),
        );
        await _scrollAndEnsureVisible(tester, emptyCard);
        expect(tester.takeException(), isNull);

        final addBtn = find.byKey(
          const Key('connections_empty_add_local_account_button'),
        );
        final importBtn = find.byKey(
          const Key('connections_empty_import_statement_button'),
        );
        await _scrollAndEnsureVisible(tester, importBtn);
        expect(tester.takeException(), isNull);

        _expectTouchTargetAtLeast48(tester, addBtn);
        _expectTouchTargetAtLeast48(tester, importBtn);

        await _captureEvidenceIfRequested(
          tester,
          boundaryKey,
          '02_connections_local_empty_dark_2x.png',
        );
      },
    );

    testWidgets(
      'renders cleanly in high-contrast light mode',
      (tester) async {
        await tester.runAsync(_ensureRealFontsLoadedForEvidence);
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final state = _buildEmptyLocalState();
        addTearDown(state.dispose);

        final boundaryKey = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: boundaryKey,
            child: AppScope(
              state: state,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: granaLightTheme(highContrast: true),
                home: const ConnectionsScreen(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final emptyCard = find.byKey(
          const Key('connections_local_empty_cta_card'),
        );
        await _scrollAndEnsureVisible(tester, emptyCard);
        expect(tester.takeException(), isNull);

        await _captureEvidenceIfRequested(
          tester,
          boundaryKey,
          '03_connections_local_empty_hc_light.png',
        );
      },
    );

    testWidgets(
      'keeps Meu Pluggy empty message in demo mode without local CTAs',
      (tester) async {
        final state = AppState(
          initialMode: AppMode.demo,
          initialConnections: const [],
          preferencesStore: InMemoryPreferencesStore(),
          encryptedCache: EncryptedCacheStore(
            storage: InMemoryCacheStorage(),
            keyStorage: InMemoryCacheStorage(),
          ),
        );
        addTearDown(state.dispose);

        await tester.pumpWidget(
          AppScope(
            state: state,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: granaLightTheme(),
              home: const ConnectionsScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('connections_local_empty_cta_card')),
          findsNothing,
        );
        expect(
          find.text(
            'Nenhum banco conectado ainda. Siga os 3 passos abaixo para '
            'conectar suas contas pelo Meu Pluggy.',
          ),
          findsOneWidget,
        );
      },
    );
  });
}
