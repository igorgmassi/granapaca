import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:granapaca/finance/model.dart';
import 'package:granapaca/finance/taxonomy.dart';
import 'package:granapaca/screens/settings_screen.dart';
import 'package:granapaca/screens/tags_management_screen.dart';
import 'package:granapaca/state/app_state.dart';
import 'package:granapaca/state/preferences_store.dart';
import 'package:granapaca/storage/cache_storage.dart';
import 'package:granapaca/storage/encrypted_cache.dart';
import 'package:granapaca/theme/grana_theme.dart';
import 'package:material_ui/material_ui.dart';

bool _fontsLoaded = false;

File? _findMaterialIconsFontFile() {
  final candidates = <String>[
    '/opt/homebrew/share/flutter',
    '/opt/homebrew/Caskroom/flutter',
    Platform.environment['FLUTTER_ROOT'] ?? '',
  ];
  for (final root in candidates) {
    if (root.isEmpty) continue;
    final direct = File(
      '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    );
    if (direct.existsSync()) return direct;
  }
  return null;
}

Future<void> _loadRealFontsIfCapturing() async {
  if (_fontsLoaded) return;
  final evidenceDir = Platform.environment['GRANAPACA_EVIDENCE_DIR']?.trim();
  if (evidenceDir == null || evidenceDir.isEmpty) return;

  Future<void> loadFamily(String family, List<String> files) async {
    final loader = FontLoader(family);
    var count = 0;
    for (final path in files) {
      final f = File(path);
      if (!f.existsSync()) continue;
      loader.addFont(
        Future<ByteData>.value(
          ByteData.sublistView(Uint8List.fromList(f.readAsBytesSync())),
        ),
      );
      count++;
    }
    if (count > 0) await loader.load();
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
  if (iconFont != null) {
    final loader = FontLoader('MaterialIcons')
      ..addFont(
        Future<ByteData>.value(
          ByteData.sublistView(Uint8List.fromList(iconFont.readAsBytesSync())),
        ),
      );
    await loader.load();
  }
  _fontsLoaded = true;
}

Future<void> _capturePng(
  WidgetTester tester,
  GlobalKey boundaryKey,
  String filename,
) async {
  final evidenceDir = Platform.environment['GRANAPACA_EVIDENCE_DIR']?.trim();
  if (evidenceDir == null || evidenceDir.isEmpty) return;
  await tester.pumpAndSettle();
  await tester.runAsync(() async {
    final boundary =
        boundaryKey.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2.0);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (bytes == null) return;
    final outDir = Directory(evidenceDir);
    if (!outDir.existsSync()) outDir.createSync(recursive: true);
    File('${outDir.path}/$filename').writeAsBytesSync(bytes.buffer.asUint8List());
  });
}

AppState _buildState({ThemeMode themeMode = ThemeMode.light}) => AppState(
  dataset: Dataset(
    banks: const [Bank('b1', 'Banco Aurora Fictício')],
    accounts: const [
      Account(
        id: 'acc-1',
        bankId: 'b1',
        name: 'Conta Principal',
        kind: AccountKind.checking,
      ),
    ],
    transactions: [
      Transaction(
        id: 1,
        accountId: 'acc-1',
        date: DateTime(2026, 3, 20),
        description: 'Feira do Bairro',
        amountCents: -4500,
        kind: TxKind.expense,
        category: SpendingCategory.food,
        tags: const ['feira', 'semanal'],
      ),
    ],
    today: DateTime(2026, 3, 28),
  ),
  preferencesStore: InMemoryPreferencesStore(themeMode: themeMode),
  encryptedCache: EncryptedCacheStore(
    storage: InMemoryCacheStorage(),
    keyStorage: InMemoryCacheStorage(),
  ),
  initialMode: AppMode.localDevice,
);

void main() {
  testWidgets(
    'Issue #177 SettingsScreen opens TagsManagementScreen and navigates back cleanly',
    (tester) async {
      await tester.runAsync(_loadRealFontsIfCapturing);
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final state = _buildState();
      addTearDown(state.dispose);
      final lightKey = GlobalKey();

      await tester.pumpWidget(
        RepaintBoundary(
          key: lightKey,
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

      final scrollable = find.byType(Scrollable).first;
      final tagsTile = find.byKey(const Key('settings_manage_tags'));
      await tester.scrollUntilVisible(tagsTile, 320, scrollable: scrollable);
      await tester.ensureVisible(tagsTile);
      await tester.pumpAndSettle();

      expect(tagsTile, findsOneWidget);
      expect(find.text('Gerenciar tags'), findsOneWidget);
      expect(find.text('2 tag(s) encontrada(s)'), findsOneWidget);
      expect(tester.getSize(tagsTile).height, greaterThanOrEqualTo(48));
      await _capturePng(tester, lightKey, '01_settings_tags_entry_light.png');

      await tester.tap(tagsTile);
      await tester.pumpAndSettle();

      expect(find.byType(TagsManagementScreen), findsOneWidget);
      expect(find.text('Tags personalizadas'), findsOneWidget);
      await _capturePng(tester, lightKey, '02_tags_management_opened.png');

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();

      expect(find.byType(TagsManagementScreen), findsNothing);
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(tagsTile, findsOneWidget);
      expect(tester.takeException(), isNull);

      final darkKey = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: darkKey,
          child: AppScope(
            state: state,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: granaDarkTheme(),
              home: const Scaffold(body: SettingsScreen()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final darkScrollable = find.byType(Scrollable).first;
      final darkTagsTile = find.byKey(const Key('settings_manage_tags'));
      await tester.scrollUntilVisible(darkTagsTile, 320, scrollable: darkScrollable);
      await tester.ensureVisible(darkTagsTile);
      await tester.pumpAndSettle();
      await _capturePng(tester, darkKey, '03_settings_tags_entry_dark.png');
      expect(tester.takeException(), isNull);
    },
  );
}
