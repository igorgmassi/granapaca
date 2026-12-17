import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../finance/model.dart';
import '../finance/taxonomy.dart';
import '../theme/grana_theme.dart';
import '../theme/pacoca_mascot.dart';

/// Expressive 3D Clay poses for the Paçoca mascot across different moments in
/// the product (Home hero, interactive chat, thinking/analyzing, privacy
/// password cover/peek, security shield, all-done celebrations, and cozy states).
enum PacocaClayPose {
  welcome,
  celebrate,
  chat,
  thinking,
  cozy,
  coverEyes,
  peek,
  shield,
}

String clayAssetForPacocaPose(PacocaClayPose pose) {
  switch (pose) {
    case PacocaClayPose.welcome:
      return 'assets/clay/pacoca_clay.png';
    case PacocaClayPose.celebrate:
      return 'assets/clay/pacoca_celebrate.png';
    case PacocaClayPose.chat:
      return 'assets/clay/pacoca_chat.png';
    case PacocaClayPose.thinking:
      return 'assets/clay/pacoca_thinking.png';
    case PacocaClayPose.cozy:
      return 'assets/clay/pacoca_cozy.png';
    case PacocaClayPose.coverEyes:
      return 'assets/clay/pacoca_cover_eyes.png';
    case PacocaClayPose.peek:
      return 'assets/clay/pacoca_peek.png';
    case PacocaClayPose.shield:
      return 'assets/clay/pacoca_shield.png';
  }
}

/// Asset path helper for bundled 3D Clay (claymorphism) miniatures.
String? clayAssetForCategory(SpendingCategory? category) {
  switch (category) {
    case SpendingCategory.housing:
      return 'assets/clay/clay_housing.png';
    case SpendingCategory.food:
      return 'assets/clay/clay_food.png';
    case SpendingCategory.transport:
      return 'assets/clay/clay_transport.png';
    case SpendingCategory.shopping:
      return 'assets/clay/clay_shopping.png';
    case SpendingCategory.health:
      return 'assets/clay/clay_health.png';
    case SpendingCategory.services:
      return 'assets/clay/clay_services.png';
    case SpendingCategory.leisure:
      return 'assets/clay/clay_leisure.png';
    case SpendingCategory.education:
      return 'assets/clay/clay_education.png';
    case SpendingCategory.other:
    case null:
      return null;
  }
}

/// Asset path helper for non-spending [TxKind]s (income, transfers, card
/// bills, cash withdrawals, investments, and refunds).
String? clayAssetForTxKind(TxKind kind) {
  switch (kind) {
    case TxKind.income:
      return 'assets/clay/clay_income.png';
    case TxKind.ownTransfer:
    case TxKind.refund:
      return 'assets/clay/clay_transfer.png';
    case TxKind.billPayment:
      return 'assets/clay/clay_credit_card.png';
    case TxKind.cashWithdrawal:
      return 'assets/clay/clay_cash.png';
    case TxKind.investment:
    case TxKind.redemption:
      return 'assets/clay/clay_investment.png';
    case TxKind.expense:
      return null;
  }
}

String _foldForClayMatch(String raw) {
  return raw
      .toLowerCase()
      .replaceAll(RegExp('[áàãâä]'), 'a')
      .replaceAll(RegExp('[éèêë]'), 'e')
      .replaceAll(RegExp('[íìîï]'), 'i')
      .replaceAll(RegExp('[óòõôö]'), 'o')
      .replaceAll(RegExp('[úùûü]'), 'u')
      .replaceAll('ç', 'c');
}

/// Resolves the most specific 3D Clay miniature for a transaction or rule by
/// inspecting its [TxKind], merchant/description keywords (fuel, rideshare,
/// bus, gym, pet, laptop, supermarket, travel, savings), and falling back to
/// [clayAssetForCategory].
String? clayAssetForMerchantOrCategory({
  String? description,
  SpendingCategory? category,
  TxKind? kind,
}) {
  if (kind != null && kind != TxKind.expense) {
    return clayAssetForTxKind(kind);
  }

  final text = description == null ? '' : _foldForClayMatch(description);
  if (text.isNotEmpty) {
    if (text.contains('posto') ||
        text.contains('combustiv') ||
        text.contains('gasolina') ||
        text.contains('etanol') ||
        text.contains('abastec')) {
      return 'assets/clay/clay_fuel.png';
    }
    if (text.contains('corrida') ||
        text.contains('uber') ||
        text.contains('taxi') ||
        text.contains('cabify') ||
        text.contains('99pop') ||
        text.contains('99 app')) {
      return 'assets/clay/clay_rideshare.png';
    }
    if (text.contains('onibus') ||
        text.contains('metro') ||
        text.contains('bilhete unico') ||
        text.contains('transporte publico')) {
      return 'assets/clay/clay_bus.png';
    }
    if (text.contains('academia') ||
        text.contains('crossfit') ||
        text.contains('pilates') ||
        text.contains('smartfit') ||
        text.contains('esporte')) {
      return 'assets/clay/clay_gym.png';
    }
    if (text.contains('pet') ||
        text.contains('racao') ||
        text.contains('veterinar') ||
        text.contains('cobasi')) {
      return 'assets/clay/clay_pet.png';
    }
    if (text.contains('notebook') ||
        text.contains('computador') ||
        text.contains('informatica') ||
        text.contains('loja byte') ||
        text.contains('teclado') ||
        text.contains('monitor')) {
      return 'assets/clay/clay_laptop.png';
    }
    if (text.contains('supermercado') ||
        text.contains('mercado') ||
        text.contains('hortifruti') ||
        text.contains('atacad') ||
        text.contains('feira')) {
      return 'assets/clay/clay_grocery.png';
    }
    if (text.contains('viagem') ||
        text.contains('passagem aerea') ||
        text.contains('hotel') ||
        text.contains('airbnb') ||
        text.contains('hospedagem')) {
      return 'assets/clay/clay_travel.png';
    }
    if (text.contains('reserva') ||
        text.contains('poupanca') ||
        text.contains('cofrinho')) {
      return 'assets/clay/clay_piggy_bank.png';
    }
  }

  return clayAssetForCategory(category);
}

/// Resolves the best 3D Clay miniature for a [Transaction] across Extrato,
/// Home recent activity, Bank detail, and TransactionDetailSheet.
String? clayAssetForTransaction(Transaction tx) =>
    clayAssetForMerchantOrCategory(
      description: tx.description,
      category: tx.category,
      kind: tx.kind,
    );

/// Resolves a contextual 3D Clay miniature for a financial goal name.
String clayAssetForGoalName(String goalName) {
  final text = _foldForClayMatch(goalName);
  if (text.contains('viagem') ||
      text.contains('ferias') ||
      text.contains('europa') ||
      text.contains('praia')) {
    return 'assets/clay/clay_travel.png';
  }
  if (text.contains('notebook') ||
      text.contains('computador') ||
      text.contains('setup') ||
      text.contains('pc')) {
    return 'assets/clay/clay_laptop.png';
  }
  if (text.contains('casa') ||
      text.contains('apartamento') ||
      text.contains('imovel') ||
      text.contains('reforma')) {
    return 'assets/clay/clay_housing.png';
  }
  if (text.contains('carro') || text.contains('moto') || text.contains('veiculo')) {
    return 'assets/clay/clay_transport.png';
  }
  if (text.contains('curso') ||
      text.contains('faculdade') ||
      text.contains('pos') ||
      text.contains('estudo')) {
    return 'assets/clay/clay_education.png';
  }
  if (text.contains('saude') || text.contains('medico')) {
    return 'assets/clay/clay_health.png';
  }
  if (text.contains('invest') || text.contains('cdb') || text.contains('aposent')) {
    return 'assets/clay/clay_investment.png';
  }
  return 'assets/clay/clay_piggy_bank.png';
}

/// Renders the bundled 3D Clay sculpture of Paçoca in the requested
/// [PacocaClayPose] cleanly without ever flashing legacy 2D vector fallbacks.
class PacocaClayArtwork extends StatelessWidget {
  const PacocaClayArtwork({
    super.key,
    this.size = 104,
    this.pose = PacocaClayPose.welcome,
    this.fallbackMood = PacocaMood.welcome,
  });

  final double size;
  final PacocaClayPose pose;
  final PacocaMood fallbackMood;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Image.asset(
        clayAssetForPacocaPose(pose),
        width: size,
        height: size,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
        gaplessPlayback: true,
        errorBuilder: (context, _, _) => DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.14),
          ),
          child: Icon(
            Icons.pets_rounded,
            size: size * 0.42,
            color: Theme.of(context).colorScheme.primary,
          ),
        ),
      ),
    );
  }
}

/// Interactive animated 3D Clay Paçoca stage that smoothly morphs between
/// [PacocaClayPose]s, gently tilts with [tiltBias] (e.g., while typing), and
/// performs a joyful finite spring hop whenever [hopSignal] increments or the
/// user taps Paçoca. Always settles cleanly (zero infinite loops).
class AnimatedPacocaClayStage extends StatefulWidget {
  const AnimatedPacocaClayStage({
    super.key,
    required this.pose,
    this.size = 48,
    this.hopSignal = 0,
    this.tiltBias = 0.0,
    this.onTap,
  });

  final PacocaClayPose pose;
  final double size;
  final int hopSignal;
  final double tiltBias;
  final VoidCallback? onTap;

  @override
  State<AnimatedPacocaClayStage> createState() =>
      _AnimatedPacocaClayStageState();
}

class _AnimatedPacocaClayStageState extends State<AnimatedPacocaClayStage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _hopController;

  @override
  void initState() {
    super.initState();
    _hopController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 460),
    );
  }

  @override
  void didUpdateWidget(covariant AnimatedPacocaClayStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.hopSignal != widget.hopSignal) {
      _triggerHop();
    }
  }

  @override
  void dispose() {
    _hopController.dispose();
    super.dispose();
  }

  void _triggerHop() {
    if (!mounted || MediaQuery.disableAnimationsOf(context)) return;
    _hopController.forward(from: 0.0);
  }

  @override
  Widget build(BuildContext context) {
    final switchDuration = GranaMotion.duration(
      context,
      const Duration(milliseconds: 280),
    );
    final tiltDuration = GranaMotion.duration(
      context,
      const Duration(milliseconds: 180),
    );

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        _triggerHop();
        widget.onTap?.call();
      },
      child: AnimatedBuilder(
        animation: _hopController,
        builder: (context, child) {
          final v = _hopController.value;
          final hop = math.sin(v * math.pi);
          final wiggle = math.sin(v * math.pi * 2) * 0.09 * (1 - v);
          final scale = 1.0 + hop * 0.11;
          return Transform.translate(
            offset: Offset(0, -7.5 * hop),
            child: Transform.rotate(
              angle: wiggle,
              child: Transform.scale(scale: scale, child: child),
            ),
          );
        },
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(end: widget.tiltBias.clamp(-0.08, 0.08)),
          duration: tiltDuration,
          curve: Curves.easeOutCubic,
          builder: (context, angle, child) =>
              Transform.rotate(angle: angle, child: child),
          child: AnimatedSwitcher(
            duration: switchDuration,
            switchInCurve: Curves.easeOutBack,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, anim) => FadeTransition(
              opacity: anim,
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.82, end: 1.0).animate(anim),
                child: child,
              ),
            ),
            child: PacocaClayArtwork(
              key: ValueKey<PacocaClayPose>(widget.pose),
              pose: widget.pose,
              size: widget.size,
              fallbackMood: widget.pose == PacocaClayPose.celebrate
                  ? PacocaMood.welcome
                  : PacocaMood.portrait,
            ),
          ),
        ),
      ),
    );
  }
}

/// Renders a 3D Clay isometric category miniature with smooth fallback to the
/// category icon when a category has no dedicated 3D asset (e.g. `other`).
class CategoryClayIcon extends StatelessWidget {
  const CategoryClayIcon({
    super.key,
    required this.category,
    this.size = 38,
    this.fallbackIconSize = 18,
    this.fallbackColor,
  });

  final SpendingCategory? category;
  final double size;
  final double fallbackIconSize;
  final Color? fallbackColor;

  @override
  Widget build(BuildContext context) {
    final asset = clayAssetForCategory(category);
    final tokens = GranaTokens.of(context);
    final color = fallbackColor ?? tokens.colorForOptionalCategory(category);

    if (asset == null) {
      return SizedBox(
        width: size,
        height: size,
        child: Center(
          child: Icon(
            iconForOptionalCategory(category),
            size: fallbackIconSize,
            color: color,
          ),
        ),
      );
    }

    return SizedBox(
      width: size,
      height: size,
      child: Image.asset(
        asset,
        width: size,
        height: size,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => Center(
          child: Icon(
            iconForOptionalCategory(category),
            size: fallbackIconSize,
            color: color,
          ),
        ),
      ),
    );
  }
}

/// Renders the smartest 3D Clay miniature for a transaction (income coins,
/// transfer arrows, card bill, cash bundle, investment sprout, merchant-level
/// miniatures like fuel/rideshare/gym/laptop/supermarket, or category fallback).
class TransactionClayIcon extends StatelessWidget {
  const TransactionClayIcon({
    super.key,
    required this.description,
    required this.kind,
    this.category,
    this.size = 32,
    this.fallbackIconSize = 18,
  });

  final String description;
  final TxKind kind;
  final SpendingCategory? category;
  final double size;
  final double fallbackIconSize;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = GranaTokens.of(context);
    final asset = clayAssetForMerchantOrCategory(
      description: description,
      category: category,
      kind: kind,
    );

    Widget fallback() {
      final iconColor = kind == TxKind.income
          ? tokens.mata
          : category != null
          ? tokens.colorForCategory(category!)
          : scheme.onSurfaceVariant;
      final icon = category != null
          ? iconForCategory(category!)
          : iconForTxKind(kind);
      return Center(
        child: Icon(icon, size: fallbackIconSize, color: iconColor),
      );
    }

    if (asset == null) {
      return SizedBox(width: size, height: size, child: fallback());
    }

    return SizedBox(
      width: size,
      height: size,
      child: Image.asset(
        asset,
        width: size,
        height: size,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => fallback(),
      ),
    );
  }
}

/// Renders a contextual 3D Clay miniature for a financial goal (cofrinho,
/// travel suitcase, laptop, house, car, investment sprout, etc.).
class GoalClayIcon extends StatelessWidget {
  const GoalClayIcon({
    super.key,
    required this.goalName,
    this.size = 30,
  });

  final String goalName;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: size,
      height: size,
      child: Image.asset(
        clayAssetForGoalName(goalName),
        width: size,
        height: size,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => Center(
          child: Icon(
            Icons.savings_outlined,
            size: size * 0.62,
            color: scheme.primary,
          ),
        ),
      ),
    );
  }
}
