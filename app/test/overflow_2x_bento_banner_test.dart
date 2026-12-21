import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:granapaca/demo/demo_data.dart';
import 'package:granapaca/finance/model.dart';
import 'package:granapaca/finance/queries.dart';
import 'package:granapaca/finance/taxonomy.dart';
import 'package:granapaca/theme/grana_theme.dart';
import 'package:granapaca/theme/grana_widgets.dart';
import 'package:granapaca/widgets/toca_bento_widgets.dart';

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

Future<void> _captureEvidence(
  WidgetTester tester,
  GlobalKey boundaryKey,
  String filename,
) async {
  final evidenceDir = Platform.environment['GRANAPACA_EVIDENCE_DIR']?.trim();
  if (evidenceDir == null || evidenceDir.isEmpty) return;

  await tester.pump();
  await tester.runAsync(() async {
    final dir = Directory(evidenceDir);
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    final boundary =
        boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2.0);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    File('${dir.path}${Platform.pathSeparator}$filename')
        .writeAsBytesSync(byteData!.buffer.asUint8List());
  });
}

Dataset _buildStressDataset() {
  final base = demoDataset();
  final banks = <Bank>[
    const Bank(
      'bank_reconnect',
      'Banco Horizonte Digital',
      colorValue: 0xFF8C3B2B,
      connectionStatus: ConnectionStatus.needsReconnect,
    ),
    const Bank(
      'bank_expiring',
      'Cooperativa Sol Nascente',
      colorValue: 0xFF2E5C4E,
      connectionStatus: ConnectionStatus.expiringSoon,
      consentDaysRemaining: 4,
    ),
    ...base.banks.take(1),
  ];
  final accounts = <Account>[
    const Account(
      id: 'acc_reconnect',
      bankId: 'bank_reconnect',
      name: 'Conta Corrente',
      kind: AccountKind.checking,
      openingBalanceCents: 452310,
      currentBalanceCents: 452310,
    ),
    const Account(
      id: 'acc_reconnect_card',
      bankId: 'bank_reconnect',
      name: 'Cartão Horizonte',
      kind: AccountKind.creditCard,
      lastFourDigits: '4821',
      closingDay: 18,
      dueDay: 25,
    ),
    const Account(
      id: 'acc_expiring',
      bankId: 'bank_expiring',
      name: 'Conta Cooperativa',
      kind: AccountKind.checking,
      openingBalanceCents: 189900,
      currentBalanceCents: 189900,
    ),
    ...base.accounts.where((a) => a.bankId == base.banks.first.id),
  ];
  final validAccountIds = accounts.map((a) => a.id).toSet();
  final txs = <Transaction>[
    Transaction(
      id: 9001,
      accountId: 'acc_reconnect_card',
      date: DateTime(2026, 12, 10),
      description: 'Supermercado Central',
      amountCents: -124580,
      kind: TxKind.expense,
      category: SpendingCategory.food,
      essentiality: Essentiality.essential,
      paymentMethod: PaymentMethod.credit,
    ),
    ...base.transactions.where((tx) => validAccountIds.contains(tx.accountId)),
  ];
  return Dataset(
    banks: banks,
    accounts: accounts,
    transactions: txs,
    today: DateTime(2026, 12, 21),
  );
}

List<HomeUpcomingBill> _sampleBills(int count) {
  const all = [
    HomeUpcomingBill(
      bankId: 'bank_reconnect',
      cardName: 'Cartão Horizonte',
      lastFourDigits: '4821',
      dueDay: 25,
      closingDay: 18,
      totalCents: 124580,
      isOpen: true,
    ),
    HomeUpcomingBill(
      bankId: 'bank_expiring',
      cardName: 'Cartão Cooperativa',
      lastFourDigits: '9910',
      dueDay: 28,
      closingDay: 21,
      totalCents: 63400,
      isOpen: false,
    ),
    HomeUpcomingBill(
      bankId: 'bank_extra',
      cardName: 'Cartão Serra',
      lastFourDigits: '1044',
      dueDay: 30,
      closingDay: 23,
      totalCents: 21950,
      isOpen: true,
    ),
  ];
  return all.take(count).toList();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final stressData = _buildStressDataset();
  final month = DateTime(2026, 12, 1);
  final monthSummary = summary(stressData, month);

  Future<void> pumpShowcase(
    WidgetTester tester, {
    required Size viewport,
    required double textScale,
    required ThemeData theme,
    required List<HomeUpcomingBill> upcomingBills,
    double? forcedWidth,
    bool showGuideAction = true,
    GlobalKey? boundaryKey,
    bool pumpRealFonts = false,
  }) async {
    if (pumpRealFonts) {
      await tester.runAsync(_ensureRealFontsLoadedForEvidence);
    }

    tester.view.physicalSize = viewport;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DemoBanner(onExploreGuide: showGuideAction ? () {} : null),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: GranaSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: GranaSpacing.sm),
              BankVisualCardsGrid(
                data: stressData,
                month: month,
                hideValues: false,
                onSelectBank: (_) {},
                onAddLocalAccount: () {},
              ),
              const SizedBox(height: GranaSpacing.lg),
              BentoAsymmetricHubRow(
                pendingReviewGroups: 4,
                totalMonthTransactions: 38,
                summaryData: monthSummary,
                hideValues: false,
                nextDueDay: upcomingBills.isEmpty
                    ? null
                    : upcomingBills.first.dueDay,
                cardLabel: 'Cartão Horizonte •••• 4821',
                upcomingBills: upcomingBills,
                onOpenReviewQueue: () {},
                onOpenAssistant: () {},
                onOpenCard: () {},
                onOpenBillBank: (_) {},
              ),
              const SizedBox(height: GranaSpacing.lg),
            ],
          ),
        ),
      ],
    );

    final widget = MaterialApp(
      theme: theme,
      home: MediaQuery(
        data: MediaQueryData(
          size: viewport,
          textScaler: TextScaler.linear(textScale),
          disableAnimations: true,
        ),
        child: RepaintBoundary(
          key: boundaryKey,
          child: Scaffold(
            body: SingleChildScrollView(
              child: forcedWidth == null
                  ? content
                  : Align(
                      alignment: Alignment.topLeft,
                      child: SizedBox(width: forcedWidth, child: content),
                    ),
            ),
          ),
        ),
      ),
    );

    await tester.pumpWidget(widget);
    await tester.pumpAndSettle();
  }

  for (final scale in [1.0, 1.5, 2.0]) {
    testWidgets(
      'DemoBanner, BankVisualCardsGrid and BentoAsymmetricHubRow have no overflow at 390x844 and ${scale}x',
      (tester) async {
        final errors = <FlutterErrorDetails>[];
        final prevHandler = FlutterError.onError;
        FlutterError.onError = (details) {
          errors.add(details);
          prevHandler?.call(details);
        };
        addTearDown(() => FlutterError.onError = prevHandler);

        for (final billCount in [0, 1, 3]) {
          await pumpShowcase(
            tester,
            viewport: const Size(390, 844),
            textScale: scale,
            theme: granaLightTheme(ambientGlowEnabled: false),
            upcomingBills: _sampleBills(billCount),
          );

          final guideButton = find.widgetWithText(
            TextButton,
            'Primeiro acesso',
          );
          final addAccountButton = find.byKey(
            const Key('home_add_local_account_button'),
          );

          expect(guideButton, findsOneWidget);
          expect(addAccountButton, findsOneWidget);

          expect(
            tester.getSize(guideButton).height,
            greaterThanOrEqualTo(GranaSpacing.alvoDeToque),
          );
          expect(
            tester.getSize(guideButton).width,
            greaterThanOrEqualTo(GranaSpacing.alvoDeToque),
          );
          expect(
            tester.getSize(addAccountButton).height,
            greaterThanOrEqualTo(GranaSpacing.alvoDeToque),
          );
          expect(
            tester.getSize(addAccountButton).width,
            greaterThanOrEqualTo(GranaSpacing.alvoDeToque),
          );
        }

        expect(
          errors.where(
            (e) => e.exceptionAsString().contains('overflowed'),
          ),
          isEmpty,
        );
      },
    );
  }

  testWidgets('no overflow in wide 520px and narrow 260px bounds at 2.0x', (
    tester,
  ) async {
    await pumpShowcase(
      tester,
      viewport: const Size(520, 900),
      textScale: 1.0,
      theme: granaLightTheme(ambientGlowEnabled: false),
      upcomingBills: _sampleBills(3),
    );
    expect(tester.takeException(), isNull);

    await pumpShowcase(
      tester,
      viewport: const Size(520, 900),
      textScale: 2.0,
      theme: granaDarkTheme(ambientGlowEnabled: false),
      upcomingBills: _sampleBills(3),
    );
    expect(tester.takeException(), isNull);

    await pumpShowcase(
      tester,
      viewport: const Size(390, 844),
      textScale: 2.0,
      theme: granaLightTheme(ambientGlowEnabled: false),
      upcomingBills: _sampleBills(1),
      forcedWidth: 260,
    );
    expect(tester.takeException(), isNull);

    await pumpShowcase(
      tester,
      viewport: const Size(390, 844),
      textScale: 2.0,
      theme: granaLightTheme(ambientGlowEnabled: false),
      upcomingBills: _sampleBills(0),
      showGuideAction: false,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('capture real-font evidence PNGs for issue 117', (tester) async {
    final configs = [
      (
        filename: '01_bento_banner_1x_light.png',
        scale: 1.0,
        theme: granaLightTheme(ambientGlowEnabled: false),
        bills: _sampleBills(2),
      ),
      (
        filename: '02_bento_banner_1_5x_light.png',
        scale: 1.5,
        theme: granaLightTheme(ambientGlowEnabled: false),
        bills: _sampleBills(2),
      ),
      (
        filename: '03_bento_banner_2x_light.png',
        scale: 2.0,
        theme: granaLightTheme(ambientGlowEnabled: false),
        bills: _sampleBills(2),
      ),
      (
        filename: '04_bento_banner_2x_dark.png',
        scale: 2.0,
        theme: granaDarkTheme(ambientGlowEnabled: false),
        bills: _sampleBills(1),
      ),
    ];

    for (final cfg in configs) {
      final key = GlobalKey();
      await pumpShowcase(
        tester,
        viewport: const Size(390, 1480),
        textScale: cfg.scale,
        theme: cfg.theme,
        upcomingBills: cfg.bills,
        boundaryKey: key,
        pumpRealFonts: true,
      );
      expect(tester.takeException(), isNull);
      await _captureEvidence(tester, key, cfg.filename);
    }

    final bentoOnlyConfigs = [
      (
        filename: '05_bento_hub_2x_light.png',
        theme: granaLightTheme(ambientGlowEnabled: false),
        bills: _sampleBills(2),
      ),
      (
        filename: '06_bento_hub_2x_dark.png',
        theme: granaDarkTheme(ambientGlowEnabled: false),
        bills: _sampleBills(1),
      ),
    ];

    for (final cfg in bentoOnlyConfigs) {
      await tester.runAsync(_ensureRealFontsLoadedForEvidence);
      final key = GlobalKey();
      tester.view.physicalSize = const Size(390, 1100);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: cfg.theme,
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(390, 1100),
              textScaler: TextScaler.linear(2.0),
              disableAnimations: true,
            ),
            child: Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(GranaSpacing.lg),
                child: RepaintBoundary(
                  key: key,
                  child: ColoredBox(
                    color: cfg.theme.scaffoldBackgroundColor,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: BentoAsymmetricHubRow(
                        pendingReviewGroups: 4,
                        totalMonthTransactions: 38,
                        summaryData: monthSummary,
                        hideValues: false,
                        nextDueDay: cfg.bills.first.dueDay,
                        cardLabel: 'Cartão Horizonte •••• 4821',
                        upcomingBills: cfg.bills,
                        onOpenReviewQueue: () {},
                        onOpenAssistant: () {},
                        onOpenCard: () {},
                        onOpenBillBank: (_) {},
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await _captureEvidence(tester, key, cfg.filename);
    }
  });
}
