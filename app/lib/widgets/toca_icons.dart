import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Custom organic rounded icon kinds styled after Iconsax / Solar Linear & Bold
/// icons (thin 1.65px rounded strokes when inactive, solid sculpted shapes with
/// clean inner cutouts when active).
enum TocaIconKind {
  home,
  wallet,
  analytics,
  sparkle,
  settings,
  bell,
  eye,
  eyeOff,
  arrowUp,
  arrowDown,
  plus,
  more,
  scan,
  checklist,
  chevronLeft,
  close,
  search,
  check,
}

/// Renders crisp organic vector icons in Linear (inactive) or Bold (active)
/// weight with zero external font dependency.
class TocaIcon extends StatelessWidget {
  const TocaIcon(
    this.kind, {
    super.key,
    this.size = 22,
    this.color,
    this.filled = false,
    this.cutoutColor,
  });

  final TocaIconKind kind;
  final double size;
  final Color? color;
  final bool filled;
  final Color? cutoutColor;

  @override
  Widget build(BuildContext context) {
    final iconTheme = IconTheme.of(context);
    final resolvedColor =
        color ?? iconTheme.color ?? Theme.of(context).colorScheme.onSurface;
    final resolvedCutout =
        cutoutColor ?? Theme.of(context).colorScheme.surfaceContainerLow;

    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _TocaIconPainter(
          kind: kind,
          color: resolvedColor,
          filled: filled,
          cutoutColor: resolvedCutout,
        ),
      ),
    );
  }
}

class _TocaIconPainter extends CustomPainter {
  const _TocaIconPainter({
    required this.kind,
    required this.color,
    required this.filled,
    required this.cutoutColor,
  });

  final TocaIconKind kind;
  final Color color;
  final bool filled;
  final Color cutoutColor;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24.0;
    canvas.save();
    canvas.scale(s, s);

    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;

    final fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    final cutoutStroke = Paint()
      ..color = cutoutColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.9
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;

    final cutoutFill = Paint()
      ..color = cutoutColor
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    switch (kind) {
      case TocaIconKind.home:
        _paintHome(canvas, stroke, fill, cutoutStroke);
      case TocaIconKind.wallet:
        _paintWallet(canvas, stroke, fill, cutoutStroke, cutoutFill);
      case TocaIconKind.analytics:
        _paintAnalytics(canvas, stroke, fill, cutoutStroke);
      case TocaIconKind.sparkle:
        _paintSparkle(canvas, stroke, fill);
      case TocaIconKind.settings:
        _paintSettings(canvas, stroke, fill, cutoutFill);
      case TocaIconKind.bell:
        _paintBell(canvas, stroke);
      case TocaIconKind.eye:
        _paintEye(canvas, stroke, fill, hidden: false);
      case TocaIconKind.eyeOff:
        _paintEye(canvas, stroke, fill, hidden: true);
      case TocaIconKind.arrowUp:
        _paintArrow(canvas, stroke, up: true);
      case TocaIconKind.arrowDown:
        _paintArrow(canvas, stroke, up: false);
      case TocaIconKind.plus:
        _paintPlus(canvas, stroke);
      case TocaIconKind.more:
        _paintMore(canvas, fill);
      case TocaIconKind.scan:
        _paintScan(canvas, stroke);
      case TocaIconKind.checklist:
        _paintChecklist(canvas, stroke);
      case TocaIconKind.chevronLeft:
        _paintChevronLeft(canvas, stroke);
      case TocaIconKind.close:
        _paintClose(canvas, stroke);
      case TocaIconKind.search:
        _paintSearch(canvas, stroke);
      case TocaIconKind.check:
        _paintCheck(canvas, stroke);
    }

    canvas.restore();
  }

  void _paintHome(
    Canvas canvas,
    Paint stroke,
    Paint fill,
    Paint cutoutStroke,
  ) {
    final house = Path()
      ..moveTo(9.02, 2.84)
      ..lineTo(3.63, 7.04)
      ..cubicTo(2.73, 7.74, 2.0, 9.23, 2.0, 10.36)
      ..lineTo(2.0, 17.77)
      ..cubicTo(2.0, 20.09, 3.89, 21.99, 6.21, 21.99)
      ..lineTo(17.79, 21.99)
      ..cubicTo(20.11, 21.99, 22.0, 20.09, 22.0, 17.78)
      ..lineTo(22.0, 10.5)
      ..cubicTo(22.0, 9.29, 21.19, 7.74, 20.2, 7.05)
      ..lineTo(14.02, 2.72)
      ..cubicTo(12.62, 1.74, 10.37, 1.79, 9.02, 2.84)
      ..close();

    if (filled) {
      canvas.drawPath(house, fill);
      // Iconic Iconsax / MeuKanto carved center vertical doorway slot
      canvas.drawLine(
        const Offset(12, 17.99),
        const Offset(12, 14.99),
        cutoutStroke..strokeWidth = 2.1,
      );
    } else {
      canvas.drawPath(house, stroke);
      canvas.drawLine(
        const Offset(12, 17.99),
        const Offset(12, 14.99),
        stroke,
      );
    }
  }

  void _paintWallet(
    Canvas canvas,
    Paint stroke,
    Paint fill,
    Paint cutoutStroke,
    Paint cutoutFill,
  ) {
    final body = RRect.fromRectAndRadius(
      const Rect.fromLTRB(2.5, 6.5, 21.5, 20.5),
      const Radius.circular(4.5),
    );
    final topFlap = Path()
      ..moveTo(6.2, 6.5)
      ..lineTo(15.2, 3.3)
      ..cubicTo(16.7, 2.8, 18.2, 3.8, 18.2, 5.4)
      ..lineTo(18.2, 6.5);

    if (filled) {
      canvas.drawPath(
        topFlap,
        stroke..strokeWidth = 1.9,
      );
      canvas.drawRRect(body, fill);
      // Clasp slot cutout on right side
      final clasp = RRect.fromRectAndRadius(
        const Rect.fromLTRB(15.2, 11.4, 21.8, 15.6),
        const Radius.circular(2.1),
      );
      canvas.drawRRect(clasp, cutoutStroke..strokeWidth = 1.5);
      canvas.drawCircle(const Offset(17.5, 13.5), 1.15, cutoutFill);
    } else {
      canvas.drawPath(topFlap, stroke);
      canvas.drawRRect(body, stroke);
      final clasp = Path()
        ..moveTo(21.5, 11.3)
        ..lineTo(17.4, 11.3)
        ..cubicTo(16.1, 11.3, 15.1, 12.3, 15.1, 13.5)
        ..cubicTo(15.1, 14.7, 16.1, 15.7, 17.4, 15.7)
        ..lineTo(21.5, 15.7);
      canvas.drawPath(clasp, stroke);
      canvas.drawCircle(const Offset(17.5, 13.5), 0.9, fill);
    }
  }

  void _paintAnalytics(
    Canvas canvas,
    Paint stroke,
    Paint fill,
    Paint cutoutStroke,
  ) {
    final box = RRect.fromRectAndRadius(
      const Rect.fromLTRB(2.5, 2.5, 21.5, 21.5),
      const Radius.circular(6.5),
    );
    if (filled) {
      canvas.drawRRect(box, fill);
      final bar = cutoutStroke..strokeWidth = 1.95;
      canvas.drawLine(const Offset(8.2, 15.8), const Offset(8.2, 12.0), bar);
      canvas.drawLine(const Offset(12.0, 15.8), const Offset(12.0, 8.2), bar);
      canvas.drawLine(const Offset(15.8, 15.8), const Offset(15.8, 10.6), bar);
    } else {
      canvas.drawRRect(box, stroke);
      canvas.drawLine(const Offset(8.2, 15.8), const Offset(8.2, 12.2), stroke);
      canvas.drawLine(const Offset(12.0, 15.8), const Offset(12.0, 8.4), stroke);
      canvas.drawLine(
        const Offset(15.8, 15.8),
        const Offset(15.8, 10.8),
        stroke,
      );
    }
  }

  void _paintSparkle(Canvas canvas, Paint stroke, Paint fill) {
    final mainStar = Path()
      ..moveTo(10.5, 3.0)
      ..quadraticBezierTo(11.3, 10.2, 18.5, 11.0)
      ..quadraticBezierTo(11.3, 11.8, 10.5, 19.0)
      ..quadraticBezierTo(9.7, 11.8, 2.5, 11.0)
      ..quadraticBezierTo(9.7, 10.2, 10.5, 3.0)
      ..close();

    final miniStar = Path()
      ..moveTo(18.8, 14.4)
      ..quadraticBezierTo(19.1, 17.2, 21.8, 17.5)
      ..quadraticBezierTo(19.1, 17.8, 18.8, 20.6)
      ..quadraticBezierTo(18.5, 17.8, 15.8, 17.5)
      ..quadraticBezierTo(18.5, 17.2, 18.8, 14.4)
      ..close();

    if (filled) {
      canvas.drawPath(mainStar, fill);
      canvas.drawPath(miniStar, fill);
    } else {
      canvas.drawPath(mainStar, stroke);
      canvas.drawPath(miniStar, stroke..strokeWidth = 1.45);
    }
  }

  void _paintSettings(
    Canvas canvas,
    Paint stroke,
    Paint fill,
    Paint cutoutFill,
  ) {
    // Soft organic hexagon (Iconsax Setting-2 / Solar Settings style)
    const cx = 12.0;
    const cy = 12.0;
    const r = 9.2;
    final pts = <Offset>[
      for (var i = 0; i < 6; i++)
        Offset(
          cx + r * math.cos((i * 60 - 90) * math.pi / 180),
          cy + r * math.sin((i * 60 - 90) * math.pi / 180),
        ),
    ];

    final hex = Path();
    for (var i = 0; i < 6; i++) {
      final prev = pts[(i + 5) % 6];
      final curr = pts[i];
      final next = pts[(i + 1) % 6];
      final p1 = Offset.lerp(curr, prev, 0.28)!;
      final p2 = Offset.lerp(curr, next, 0.28)!;
      if (i == 0) {
        hex.moveTo(p1.dx, p1.dy);
      } else {
        hex.lineTo(p1.dx, p1.dy);
      }
      hex.quadraticBezierTo(curr.dx, curr.dy, p2.dx, p2.dy);
    }
    hex.close();

    if (filled) {
      canvas.drawPath(hex, fill);
      canvas.drawCircle(const Offset(cx, cy), 3.3, cutoutFill);
    } else {
      canvas.drawPath(hex, stroke);
      canvas.drawCircle(const Offset(cx, cy), 2.9, stroke);
    }
  }

  void _paintBell(Canvas canvas, Paint stroke) {
    final dome = Path()
      ..moveTo(12.0, 2.9)
      ..cubicTo(8.7, 2.9, 6.0, 5.6, 6.0, 8.9)
      ..lineTo(6.0, 11.8)
      ..cubicTo(6.0, 12.5, 5.7, 13.4, 5.3, 14.0)
      ..lineTo(4.2, 15.8)
      ..cubicTo(3.5, 17.0, 4.0, 18.3, 5.3, 18.7)
      ..cubicTo(9.7, 20.1, 14.3, 20.1, 18.7, 18.7)
      ..cubicTo(19.9, 18.3, 20.5, 17.0, 19.8, 15.8)
      ..lineTo(18.7, 14.0)
      ..cubicTo(18.3, 13.4, 18.0, 12.5, 18.0, 11.8)
      ..lineTo(18.0, 8.9)
      ..cubicTo(18.0, 5.6, 15.3, 2.9, 12.0, 2.9)
      ..close();
    canvas.drawPath(dome, stroke);

    // Clapper arc at bottom
    final clapper = Path()
      ..moveTo(9.5, 19.6)
      ..cubicTo(10.0, 21.1, 11.0, 21.8, 12.0, 21.8)
      ..cubicTo(13.0, 21.8, 14.0, 21.1, 14.5, 19.6);
    canvas.drawPath(clapper, stroke);
  }

  void _paintEye(Canvas canvas, Paint stroke, Paint fill, {required bool hidden}) {
    final outline = Path()
      ..moveTo(2.4, 12.0)
      ..cubicTo(4.8, 7.2, 8.2, 5.4, 12.0, 5.4)
      ..cubicTo(15.8, 5.4, 19.2, 7.2, 21.6, 12.0)
      ..cubicTo(19.2, 16.8, 15.8, 18.6, 12.0, 18.6)
      ..cubicTo(8.2, 18.6, 4.8, 16.8, 2.4, 12.0)
      ..close();
    canvas.drawPath(outline, stroke);
    canvas.drawCircle(const Offset(12.0, 12.0), 3.0, stroke);
    if (!hidden) {
      canvas.drawCircle(const Offset(12.0, 12.0), 1.1, fill);
    } else {
      canvas.drawLine(const Offset(4.2, 19.8), const Offset(19.8, 4.2), stroke);
    }
  }

  void _paintArrow(Canvas canvas, Paint stroke, {required bool up}) {
    canvas.drawLine(const Offset(12, 5.5), const Offset(12, 18.5), stroke);
    final head = Path();
    if (up) {
      head
        ..moveTo(7.5, 10.0)
        ..lineTo(12, 5.5)
        ..lineTo(16.5, 10.0);
    } else {
      head
        ..moveTo(7.5, 14.0)
        ..lineTo(12, 18.5)
        ..lineTo(16.5, 14.0);
    }
    canvas.drawPath(head, stroke);
  }

  void _paintPlus(Canvas canvas, Paint stroke) {
    canvas.drawLine(const Offset(12, 5.8), const Offset(12, 18.2), stroke);
    canvas.drawLine(const Offset(5.8, 12), const Offset(18.2, 12), stroke);
  }

  void _paintMore(Canvas canvas, Paint fill) {
    canvas.drawCircle(const Offset(6.5, 12), 1.5, fill);
    canvas.drawCircle(const Offset(12.0, 12), 1.5, fill);
    canvas.drawCircle(const Offset(17.5, 12), 1.5, fill);
  }

  void _paintScan(Canvas canvas, Paint stroke) {
    final corners = Path()
      ..moveTo(4, 8.2)
      ..lineTo(4, 6.2)
      ..quadraticBezierTo(4, 4, 6.2, 4)
      ..lineTo(8.2, 4)
      ..moveTo(15.8, 4)
      ..lineTo(17.8, 4)
      ..quadraticBezierTo(20, 4, 20, 6.2)
      ..lineTo(20, 8.2)
      ..moveTo(20, 15.8)
      ..lineTo(20, 17.8)
      ..quadraticBezierTo(20, 20, 17.8, 20)
      ..lineTo(15.8, 20)
      ..moveTo(8.2, 20)
      ..lineTo(6.2, 20)
      ..quadraticBezierTo(4, 20, 4, 17.8)
      ..lineTo(4, 15.8);
    canvas.drawPath(corners, stroke);
    canvas.drawLine(const Offset(7.2, 12), const Offset(16.8, 12), stroke);
  }

  void _paintChecklist(Canvas canvas, Paint stroke) {
    final box = RRect.fromRectAndRadius(
      const Rect.fromLTRB(3.2, 3.2, 20.8, 20.8),
      const Radius.circular(5.5),
    );
    canvas.drawRRect(box, stroke);
    final check = Path()
      ..moveTo(7.4, 10.2)
      ..lineTo(8.8, 11.6)
      ..lineTo(11.3, 8.8);
    canvas.drawPath(check, stroke..strokeWidth = 1.55);
    canvas.drawLine(const Offset(13.2, 10.2), const Offset(16.8, 10.2), stroke);
    canvas.drawLine(const Offset(7.6, 15.2), const Offset(16.8, 15.2), stroke);
  }

  void _paintChevronLeft(Canvas canvas, Paint stroke) {
    final chevron = Path()
      ..moveTo(14.8, 5.8)
      ..lineTo(8.8, 11.8)
      ..quadraticBezierTo(8.5, 12.0, 8.8, 12.2)
      ..lineTo(14.8, 18.2);
    canvas.drawPath(chevron, stroke..strokeWidth = 1.9);
  }

  void _paintClose(Canvas canvas, Paint stroke) {
    final p = stroke..strokeWidth = 1.85;
    canvas.drawLine(const Offset(6.8, 6.8), const Offset(17.2, 17.2), p);
    canvas.drawLine(const Offset(17.2, 6.8), const Offset(6.8, 17.2), p);
  }

  void _paintSearch(Canvas canvas, Paint stroke) {
    canvas.drawCircle(const Offset(11.0, 11.0), 7.2, stroke);
    canvas.drawLine(const Offset(16.5, 16.5), const Offset(20.2, 20.2), stroke);
  }

  void _paintCheck(Canvas canvas, Paint stroke) {
    final path = Path()
      ..moveTo(5.2, 12.4)
      ..lineTo(9.8, 17.0)
      ..lineTo(19.0, 7.6);
    canvas.drawPath(path, stroke..strokeWidth = 2.0);
  }

  @override
  bool shouldRepaint(covariant _TocaIconPainter oldDelegate) =>
      oldDelegate.kind != kind ||
      oldDelegate.color != color ||
      oldDelegate.filled != filled ||
      oldDelegate.cutoutColor != cutoutColor;
}
