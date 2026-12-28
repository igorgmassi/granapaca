import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:granapaca/demo/demo_data.dart';
import 'package:granapaca/finance/model.dart';
import 'package:granapaca/main.dart';
import 'package:granapaca/state/preferences_store.dart';
import 'package:granapaca/theme/grana_theme.dart';
import 'package:granapaca/widgets/toca_bento_widgets.dart';
import 'package:material_ui/material_ui.dart';

double _contrastRatio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final lighter = math.max(la, lb);
  final darker = math.min(la, lb);
  return (lighter + 0.05) / (darker + 0.05);
}

void main() {
  test('app_shell.dart has zero Color(0x...) literals', () {
    final source = File('lib/screens/app_shell.dart').readAsStringSync();
    final matches = RegExp(r'Color\(0x[0-9A-Fa-f]+\)').allMatches(source);
    expect(matches, isEmpty);
  });

  test(
    'toca_bento_widgets.dart retains only leather finish and EMV chip artwork hex literals',
    () {
      final source = File(
        'lib/widgets/toca_bento_widgets.dart',
      ).readAsStringSync();
      final lines = source.split('\n');
      final hexPattern = RegExp(r'Color\(0x[0-9A-Fa-f]+\)');

      String? currentScope;
      var emvDepth = 0;
      final unexpected = <String>[];
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        if (line.contains('static const _finishes = [')) {
          currentScope = 'finishes';
        } else if (currentScope == 'finishes' && line.trim() == '];') {
          currentScope = null;
        } else if (line.contains('class _EmvChipPainter')) {
          currentScope = 'emvChip';
          emvDepth = '{'.allMatches(line).length - '}'.allMatches(line).length;
        } else if (currentScope == 'emvChip') {
          emvDepth += '{'.allMatches(line).length - '}'.allMatches(line).length;
          if (emvDepth <= 0) {
            currentScope = null;
          }
        }

        if (currentScope == null && hexPattern.hasMatch(line)) {
          unexpected.add('${i + 1}: ${line.trim()}');
        }
      }

      expect(unexpected, isEmpty);
    },
  );

  test('dock and hero token pairs keep WCAG contrast across high contrast themes', () {
    expect(
      _contrastRatio(
        granaHighContrastDarkColorScheme.onSurfaceVariant,
        granaHighContrastDarkColorScheme.surface,
      ),
      greaterThanOrEqualTo(7.0),
    );
    expect(
      _contrastRatio(
        granaDarkColorScheme.onSurfaceVariant,
        granaDarkColorScheme.surfaceContainerLow,
      ),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      _contrastRatio(
        granaHighContrastLightColorScheme.onErrorContainer,
        granaHighContrastLightColorScheme.errorContainer,
      ),
      greaterThanOrEqualTo(7.0),
    );
    expect(
      _contrastRatio(
        granaHighContrastDarkColorScheme.onErrorContainer,
        granaHighContrastDarkColorScheme.errorContainer,
      ),
      greaterThanOrEqualTo(7.0),
    );
    expect(
      _contrastRatio(
        GranaTokens.highContrastLight.sobreMilho,
        GranaTokens.highContrastLight.milho,
      ),
      greaterThanOrEqualTo(7.0),
    );
    expect(
      _contrastRatio(
        GranaTokens.highContrastDark.sobreMilho,
        GranaTokens.highContrastDark.milho,
      ),
      greaterThanOrEqualTo(7.0),
    );
    for (final baseError in [
      granaLightColorScheme.error,
      granaHighContrastLightColorScheme.error,
    ]) {
      expect(
        _contrastRatio(Colors.white, baseError),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrastRatio(
          Colors.white,
          Color.lerp(baseError, Colors.black, 0.14)!,
        ),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrastRatio(
          Colors.white,
          Color.lerp(baseError, Colors.black, 0.30)!,
        ),
        greaterThanOrEqualTo(7.0),
      );
    }
    final hcFlexible = Color.lerp(
      Colors.white,
      GranaTokens.dark.accentPillStart,
      0.56,
    )!;
    expect(
      _contrastRatio(hcFlexible, GranaTokens.highContrastLight.heroGradientLight.last),
      greaterThanOrEqualTo(7.0),
    );
    expect(
      _contrastRatio(hcFlexible, GranaTokens.highContrastDark.heroGradientDark.last),
      greaterThanOrEqualTo(7.0),
    );
    final walletMid = Color.lerp(
      GranaTokens.dark.heroGradientDark[1],
      Colors.black,
      0.22,
    )!;
    expect(_contrastRatio(Colors.white, walletMid), greaterThanOrEqualTo(6.0));
  });

  testWidgets(
    'renders AppShell and Bento widgets cleanly in light, dark, HC light, and HC dark',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      for (final scenario in [
        (mode: ThemeMode.light, hc: false),
        (mode: ThemeMode.dark, hc: false),
        (mode: ThemeMode.light, hc: true),
        (mode: ThemeMode.dark, hc: true),
      ]) {
        final store = InMemoryPreferencesStore(
          themeMode: scenario.mode,
          highContrast: scenario.hc,
        );
        await tester.pumpWidget(
          GranaPaCaApp(
            key: ValueKey<String>('${scenario.mode.name}-${scenario.hc}'),
            preferencesStore: store,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('home_hero_bento_card')), findsOneWidget);
        expect(find.byKey(const Key('quick_actions_button')), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'uses scheme.errorContainer and tokens.milho on bank status badges in HC light',
    (tester) async {
      final base = demoDataset();
      final modifiedBanks = [
        for (final bank in base.banks)
          if (bank.id == base.banks.first.id)
            Bank(
              bank.id,
              bank.name,
              colorValue: bank.colorValue,
              connectionStatus: ConnectionStatus.needsReconnect,
              lastSyncedLabel: bank.lastSyncedLabel,
            )
          else if (bank.id == base.banks[1].id)
            Bank(
              bank.id,
              bank.name,
              colorValue: bank.colorValue,
              connectionStatus: ConnectionStatus.expiringSoon,
              lastSyncedLabel: bank.lastSyncedLabel,
            )
          else
            bank,
      ];
      final dataset = Dataset(
        banks: modifiedBanks,
        accounts: base.accounts,
        transactions: base.transactions,
        today: base.today,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: granaLightTheme(highContrast: true),
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  BankVisualCardsGrid(
                    data: dataset,
                    month: base.today,
                    hideValues: false,
                    onSelectBank: (_) {},
                  ),
                  TocaHeroBalanceCard(
                    summaryData: const (
                      balanceCents: -80000,
                      spentCents: 180000,
                      receivedCents: 100000,
                      leftoverCents: -80000,
                      cardBillCents: 50000,
                    ),
                    essentialityShares: const [],
                    monthLabel: 'Mar/2026',
                    hideValues: false,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final reconnectText = tester.widget<Text>(find.text('Reconectar'));
      expect(
        reconnectText.style?.color,
        granaHighContrastLightColorScheme.onErrorContainer,
      );
      final renewText = tester.widget<Text>(find.text('Renovar'));
      expect(
        renewText.style?.color,
        GranaTokens.highContrastLight.sobreMilho,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
