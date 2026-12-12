import 'package:flutter/material.dart';
import 'package:catatan_keuangan_pintar/core/theme/brand.dart';

enum CoinVloIconKind {
  home,
  chat,
  add,
  history,
  menu,
  assistant,
  send,
  expense,
  income,
  gold,
  saving,
  investment,
  transfer,
  wallet,
  budget,
  recurring,
  goal,
  category,
  manualEdit,
  notifications,
  sync,
  settings,
  pdf,
  scan,
  installment,
  iou,
  csv,
  mic,
  cloudOnline,
  cloudOffline,
  group,
  person,
  trendUp,
  trendDown,
  shield,
  calendar,
  search,
  undo,
  trash,
  sparkles,
  share,
}

/// Maps a CoinVlo transaction `type` + `isIncome` to its original icon kind.
CoinVloIconKind coinVloIconForTxType(String? type, {bool isIncome = false}) {
  final t = (type ?? '').trim().toLowerCase();
  if (t == 'transfer' || t == 'transfer_in' || t == 'transfer_out') {
    return CoinVloIconKind.transfer;
  }
  if (t == 'saving' || t == 'saving_out') return CoinVloIconKind.saving;
  if (t == 'investment' || t == 'investment_out') {
    return CoinVloIconKind.investment;
  }
  if (t == 'gold' || t == 'gold_buy' || t == 'gold_sell') {
    return CoinVloIconKind.gold;
  }
  if (isIncome || t == 'income') return CoinVloIconKind.income;
  return CoinVloIconKind.expense;
}

/// Custom vector icons drawn with CoinVlo's geometric language (rounded caps,
/// bento coin dot, and flowing V-wave motif) so navigation, chat bot avatars,
/// and quick-add actions never look like generic Material templates.
class CoinVloIcon extends StatelessWidget {
  final CoinVloIconKind kind;
  final double size;
  final Color? color;
  final Color? accentColor;
  final bool selected;

  /// Takes the colour of the surrounding [IconTheme] (inside buttons, tiles,
  /// chips) the way a Material [Icon] does, instead of the default muted tone.
  final bool inheritColor;

  const CoinVloIcon(
    this.kind, {
    super.key,
    this.size = 24,
    this.color,
    this.accentColor,
    this.selected = false,
    this.inheritColor = false,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final resolvedColor =
        color ??
        (inheritColor ? IconTheme.of(context).color : null) ??
        (selected ? cs.primary : cs.onSurfaceVariant);
    final resolvedAccent = accentColor ?? CoinVloBrand.gold;

    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _CoinVloIconPainter(
          kind: kind,
          color: resolvedColor,
          accent: resolvedAccent,
          selected: selected,
          surfaceColor: cs.surface,
        ),
      ),
    );
  }
}

class _CoinVloIconPainter extends CustomPainter {
  final CoinVloIconKind kind;
  final Color color;
  final Color accent;
  final bool selected;
  final Color surfaceColor;

  _CoinVloIconPainter({
    required this.kind,
    required this.color,
    required this.accent,
    required this.selected,
    required this.surfaceColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final scale = s / 24.0;
    canvas.save();
    canvas.scale(scale, scale);

    switch (kind) {
      case CoinVloIconKind.home:
        _drawHome(canvas);
      case CoinVloIconKind.chat:
        _drawChat(canvas);
      case CoinVloIconKind.add:
        _drawAdd(canvas);
      case CoinVloIconKind.history:
        _drawHistory(canvas);
      case CoinVloIconKind.menu:
        _drawMenu(canvas);
      case CoinVloIconKind.assistant:
        _drawAssistant(canvas);
      case CoinVloIconKind.send:
        _drawSend(canvas);
      case CoinVloIconKind.expense:
        _drawFlowArrow(canvas, outgoing: true);
      case CoinVloIconKind.income:
        _drawFlowArrow(canvas, outgoing: false);
      case CoinVloIconKind.gold:
        _drawGold(canvas);
      case CoinVloIconKind.saving:
        _drawSaving(canvas);
      case CoinVloIconKind.investment:
        _drawInvestment(canvas);
      case CoinVloIconKind.transfer:
        _drawTransfer(canvas);
      case CoinVloIconKind.wallet:
        _drawWallet(canvas);
      case CoinVloIconKind.budget:
        _drawBudget(canvas);
      case CoinVloIconKind.recurring:
        _drawRecurring(canvas);
      case CoinVloIconKind.goal:
        _drawGoal(canvas);
      case CoinVloIconKind.category:
        _drawCategory(canvas);
      case CoinVloIconKind.manualEdit:
        _drawManualEdit(canvas);
      case CoinVloIconKind.notifications:
        _drawNotifications(canvas);
      case CoinVloIconKind.sync:
        _drawSync(canvas);
      case CoinVloIconKind.settings:
        _drawSettings(canvas);
      case CoinVloIconKind.pdf:
        _drawPdf(canvas);
      case CoinVloIconKind.scan:
        _drawScan(canvas);
      case CoinVloIconKind.installment:
        _drawInstallment(canvas);
      case CoinVloIconKind.iou:
        _drawIou(canvas);
      case CoinVloIconKind.csv:
        _drawCsv(canvas);
      case CoinVloIconKind.mic:
        _drawMic(canvas);
      case CoinVloIconKind.cloudOnline:
        _drawCloud(canvas, online: true);
      case CoinVloIconKind.cloudOffline:
        _drawCloud(canvas, online: false);
      case CoinVloIconKind.group:
        _drawGroup(canvas);
      case CoinVloIconKind.person:
        _drawPerson(canvas);
      case CoinVloIconKind.trendUp:
        _drawTrend(canvas, up: true);
      case CoinVloIconKind.trendDown:
        _drawTrend(canvas, up: false);
      case CoinVloIconKind.shield:
        _drawShield(canvas);
      case CoinVloIconKind.calendar:
        _drawCalendar(canvas);
      case CoinVloIconKind.search:
        _drawSearch(canvas);
      case CoinVloIconKind.undo:
        _drawUndo(canvas);
      case CoinVloIconKind.trash:
        _drawTrash(canvas);
      case CoinVloIconKind.sparkles:
        _drawSparkles(canvas);
      case CoinVloIconKind.share:
        _drawShare(canvas);
    }

    canvas.restore();
  }

  Paint _stroke(double width, [Color? c]) => Paint()
    ..color = c ?? color
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  Paint _fill([Color? c]) => Paint()
    ..color = c ?? color
    ..style = PaintingStyle.fill;

  void _drawHome(Canvas canvas) {
    // Rounded roof + vault body with coin-arch door
    final house = Path()
      ..moveTo(3.5, 10.6)
      ..lineTo(10.8, 4.4)
      ..quadraticBezierTo(12.0, 3.4, 13.2, 4.4)
      ..lineTo(20.5, 10.6)
      ..lineTo(20.5, 18.2)
      ..quadraticBezierTo(20.5, 20.5, 18.2, 20.5)
      ..lineTo(5.8, 20.5)
      ..quadraticBezierTo(3.5, 20.5, 3.5, 18.2)
      ..close();

    if (selected) {
      canvas.drawPath(house, _fill());
      // Coin-slot arch door cutout
      final door = RRect.fromRectAndCorners(
        const Rect.fromLTWH(9.6, 12.6, 4.8, 7.9),
        topLeft: const Radius.circular(2.4),
        topRight: const Radius.circular(2.4),
      );
      canvas.drawRRect(door, _fill(surfaceColor));
      // Small coin accent dot under peak
      canvas.drawCircle(const Offset(12.0, 8.8), 1.3, _fill(accent));
    } else {
      canvas.drawPath(house, _stroke(1.9));
      final arch = Path()
        ..moveTo(9.8, 20.3)
        ..lineTo(9.8, 15.0)
        ..arcToPoint(
          const Offset(14.2, 15.0),
          radius: const Radius.circular(2.2),
        )
        ..lineTo(14.2, 20.3);
      canvas.drawPath(arch, _stroke(1.8));
    }
  }

  void _drawChat(Canvas canvas) {
    // Organic CoinVlo speech pill with bottom-left tail & inner coin-wave bar
    final bubble = Path()
      ..moveTo(6.2, 4.2)
      ..lineTo(17.8, 4.2)
      ..quadraticBezierTo(20.8, 4.2, 20.8, 7.2)
      ..lineTo(20.8, 14.5)
      ..quadraticBezierTo(20.8, 17.5, 17.8, 17.5)
      ..lineTo(8.5, 17.5)
      ..lineTo(4.2, 20.4)
      ..quadraticBezierTo(3.4, 20.9, 3.4, 19.9)
      ..lineTo(3.4, 7.2)
      ..quadraticBezierTo(3.4, 4.2, 6.2, 4.2)
      ..close();

    if (selected) {
      canvas.drawPath(bubble, _fill());
      // Subtle flowing V-wave inside bubble in surface color
      final wave = Path()
        ..moveTo(7.4, 11.2)
        ..quadraticBezierTo(9.0, 9.2, 10.6, 11.4)
        ..lineTo(11.9, 13.0)
        ..lineTo(16.6, 8.8);
      canvas.drawPath(wave, _stroke(1.9, surfaceColor));
    } else {
      canvas.drawPath(bubble, _stroke(1.9));
      final wave = Path()
        ..moveTo(7.6, 11.2)
        ..quadraticBezierTo(9.1, 9.5, 10.6, 11.3)
        ..lineTo(11.9, 12.8)
        ..lineTo(16.4, 9.0);
      canvas.drawPath(wave, _stroke(1.7));
    }
  }

  void _drawAdd(Canvas canvas) {
    canvas.drawLine(
      const Offset(12, 5.5),
      const Offset(12, 18.5),
      _stroke(2.5),
    );
    canvas.drawLine(
      const Offset(5.5, 12),
      const Offset(18.5, 12),
      _stroke(2.5),
    );
  }

  void _drawHistory(Canvas canvas) {
    // Rounded ledger sheet with subtle coin dot + staggered ledger lines
    final sheet = RRect.fromRectAndRadius(
      const Rect.fromLTWH(4.5, 3.2, 15.0, 17.6),
      const Radius.circular(4.2),
    );
    if (selected) {
      canvas.drawRRect(sheet, _fill());
      canvas.drawCircle(const Offset(15.6, 7.2), 1.4, _fill(accent));
      canvas.drawLine(
        const Offset(7.8, 7.2),
        const Offset(12.2, 7.2),
        _stroke(1.8, surfaceColor),
      );
      canvas.drawLine(
        const Offset(7.8, 11.8),
        const Offset(16.2, 11.8),
        _stroke(1.8, surfaceColor),
      );
      canvas.drawLine(
        const Offset(7.8, 16.0),
        const Offset(13.6, 16.0),
        _stroke(1.8, surfaceColor),
      );
    } else {
      canvas.drawRRect(sheet, _stroke(1.9));
      canvas.drawCircle(const Offset(15.6, 7.2), 1.2, _fill());
      canvas.drawLine(
        const Offset(7.8, 7.2),
        const Offset(12.2, 7.2),
        _stroke(1.8),
      );
      canvas.drawLine(
        const Offset(7.8, 11.8),
        const Offset(16.2, 11.8),
        _stroke(1.8),
      );
      canvas.drawLine(
        const Offset(7.8, 16.0),
        const Offset(13.6, 16.0),
        _stroke(1.8),
      );
    }
  }

  void _drawMenu(Canvas canvas) {
    // CoinVlo Bento 4-tile grid: 3 rounded squares + 1 coin circle top-right
    final paint = selected ? _fill() : _stroke(1.85);
    const r = Radius.circular(2.4);

    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(4.0, 4.0, 6.8, 6.8), r),
      paint,
    );
    canvas.drawCircle(
      const Offset(16.6, 7.4),
      3.4,
      selected ? _fill(accent) : paint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(4.0, 13.2, 6.8, 6.8), r),
      paint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(13.2, 13.2, 6.8, 6.8), r),
      paint,
    );
  }

  void _drawAssistant(Canvas canvas) {
    // Mini CoinVlo emblem: open circular ring + V-wave + gold coin dot
    final ring = Rect.fromCircle(center: const Offset(12, 12), radius: 8.6);
    // Top-left & bottom circular arc
    canvas.drawArc(ring, -2.55, 2.25, false, _stroke(2.1));
    canvas.drawArc(ring, 0.35, 2.35, false, _stroke(2.1));
    // Upper-right gold arc & coin dot
    canvas.drawArc(ring, -1.4, 0.72, false, _stroke(2.1, accent));
    canvas.drawCircle(const Offset(18.6, 7.2), 1.4, _fill(accent));
    // Signature CoinVlo flowing V-wave
    final vWave = Path()
      ..moveTo(4.6, 12.8)
      ..quadraticBezierTo(7.4, 9.2, 9.8, 12.6)
      ..lineTo(11.6, 15.2)
      ..quadraticBezierTo(15.2, 10.6, 19.6, 9.8);
    canvas.drawPath(vWave, _stroke(2.2));
  }

  void _drawSend(Canvas canvas) {
    final plane = Path()
      ..moveTo(4.2, 5.0)
      ..lineTo(19.8, 12.0)
      ..lineTo(4.2, 19.0)
      ..lineTo(7.4, 12.0)
      ..close();
    canvas.drawPath(plane, _fill());
    canvas.drawLine(
      const Offset(7.4, 12.0),
      const Offset(13.5, 12.0),
      _stroke(1.7, surfaceColor),
    );
  }

  void _drawFlowArrow(Canvas canvas, {required bool outgoing}) {
    // Rounded coin-ring frame + crisp diagonal arrow inside
    canvas.drawCircle(const Offset(12, 12), 8.6, _stroke(1.8));
    if (outgoing) {
      canvas.drawLine(
        const Offset(8.8, 15.2),
        const Offset(15.0, 9.0),
        _stroke(2.1),
      );
      canvas.drawLine(
        const Offset(10.2, 9.0),
        const Offset(15.0, 9.0),
        _stroke(2.1),
      );
      canvas.drawLine(
        const Offset(15.0, 9.0),
        const Offset(15.0, 13.8),
        _stroke(2.1),
      );
    } else {
      canvas.drawLine(
        const Offset(15.2, 8.8),
        const Offset(9.0, 15.0),
        _stroke(2.1),
      );
      canvas.drawLine(
        const Offset(9.0, 10.2),
        const Offset(9.0, 15.0),
        _stroke(2.1),
      );
      canvas.drawLine(
        const Offset(9.0, 15.0),
        const Offset(13.8, 15.0),
        _stroke(2.1),
      );
    }
  }

  void _drawGold(Canvas canvas) {
    // Stacked bullion ingots + beveled facet + glint coin dot
    final bottomBar = Path()
      ..moveTo(4.0, 18.6)
      ..lineTo(6.0, 13.6)
      ..lineTo(18.0, 13.6)
      ..lineTo(20.0, 18.6)
      ..close();
    final topBar = Path()
      ..moveTo(6.4, 13.6)
      ..lineTo(8.3, 8.4)
      ..lineTo(15.7, 8.4)
      ..lineTo(17.6, 13.6)
      ..close();
    canvas.drawPath(bottomBar, _stroke(1.9));
    canvas.drawPath(topBar, _stroke(1.9));
    // Facet shine line across top ingot
    canvas.drawLine(
      const Offset(9.4, 10.7),
      const Offset(14.6, 10.7),
      _stroke(1.5),
    );
    // Gold sparkle coin dot upper-right
    canvas.drawCircle(const Offset(18.5, 6.2), 1.7, _fill(accent));
  }

  void _drawSaving(Canvas canvas) {
    // Rounded vault body + top coin slot + dropped coin dot
    final box = RRect.fromRectAndRadius(
      const Rect.fromLTWH(4.4, 8.2, 15.2, 12.2),
      const Radius.circular(3.8),
    );
    canvas.drawRRect(box, _stroke(1.9));
    // Coin slot slit
    canvas.drawLine(
      const Offset(9.2, 11.6),
      const Offset(14.8, 11.6),
      _stroke(1.8),
    );
    // Floating coin dropping in
    canvas.drawCircle(const Offset(12.0, 5.0), 2.1, _fill(accent));
    // Base vault latch detail
    canvas.drawCircle(const Offset(12.0, 16.0), 1.4, _fill());
  }

  void _drawInvestment(Canvas canvas) {
    // Open L-frame + rising trajectory ending in summit coin node
    final frame = Path()
      ..moveTo(4.4, 5.2)
      ..lineTo(4.4, 18.8)
      ..lineTo(19.6, 18.8);
    canvas.drawPath(frame, _stroke(1.8));
    final curve = Path()
      ..moveTo(7.4, 15.6)
      ..lineTo(11.2, 11.4)
      ..lineTo(14.0, 13.4)
      ..lineTo(18.6, 7.6);
    canvas.drawPath(curve, _stroke(2.1));
    canvas.drawCircle(const Offset(18.6, 7.6), 2.1, _fill(accent));
  }

  void _drawTransfer(Canvas canvas) {
    // Twin opposing horizontal flow rails with directional heads
    canvas.drawLine(
      const Offset(5.0, 8.8),
      const Offset(18.8, 8.8),
      _stroke(2.0),
    );
    canvas.drawLine(
      const Offset(15.2, 5.4),
      const Offset(18.8, 8.8),
      _stroke(2.0),
    );
    canvas.drawLine(
      const Offset(15.2, 12.2),
      const Offset(18.8, 8.8),
      _stroke(2.0),
    );

    canvas.drawLine(
      const Offset(19.0, 15.2),
      const Offset(5.2, 15.2),
      _stroke(2.0, accent),
    );
    canvas.drawLine(
      const Offset(8.8, 11.8),
      const Offset(5.2, 15.2),
      _stroke(2.0, accent),
    );
    canvas.drawLine(
      const Offset(8.8, 18.6),
      const Offset(5.2, 15.2),
      _stroke(2.0, accent),
    );
  }

  void _drawWallet(Canvas canvas) {
    // Slanted top card edge + rounded wallet + clasp flap with coin dot
    final body = RRect.fromRectAndRadius(
      const Rect.fromLTWH(3.8, 7.0, 16.4, 13.2),
      const Radius.circular(3.8),
    );
    canvas.drawRRect(body, _stroke(1.9));
    // Peeking card fold on top
    final cardTop = Path()
      ..moveTo(6.2, 7.0)
      ..lineTo(15.4, 4.4)
      ..quadraticBezierTo(17.2, 3.9, 17.6, 5.8)
      ..lineTo(17.8, 7.0);
    canvas.drawPath(cardTop, _stroke(1.7));
    // Clasp tongue on right
    final clasp = RRect.fromRectAndRadius(
      const Rect.fromLTWH(13.6, 11.2, 6.6, 4.8),
      const Radius.circular(2.4),
    );
    canvas.drawRRect(clasp, _stroke(1.8));
    canvas.drawCircle(const Offset(16.2, 13.6), 1.3, _fill(accent));
  }

  void _drawBudget(Canvas canvas) {
    // Split ring chart: 270° base arc + separated coin-accent slice
    final ring = Rect.fromCircle(center: const Offset(11.4, 12.6), radius: 7.4);
    canvas.drawArc(ring, 0.2, 4.4, false, _stroke(2.2));
    // Separated upper-right wedge
    final slice = Path()
      ..moveTo(13.6, 10.4)
      ..lineTo(13.6, 4.2)
      ..arcToPoint(const Offset(19.8, 10.4), radius: const Radius.circular(6.2))
      ..close();
    canvas.drawPath(slice, _stroke(1.9, accent));
  }

  void _drawRecurring(Canvas canvas) {
    // Circular cycle arc with arrowhead & center coin beat
    final ring = Rect.fromCircle(center: const Offset(12, 12), radius: 7.8);
    canvas.drawArc(ring, -1.2, 4.9, false, _stroke(2.0));
    // Arrowhead at top
    canvas.drawLine(
      const Offset(12.2, 4.2),
      const Offset(15.4, 3.2),
      _stroke(1.9),
    );
    canvas.drawLine(
      const Offset(12.2, 4.2),
      const Offset(14.0, 7.2),
      _stroke(1.9),
    );
    canvas.drawCircle(const Offset(12, 12), 2.3, _fill(accent));
  }

  void _drawGoal(Canvas canvas) {
    // Precision concentric rings + ascending flag peak + bullseye coin
    canvas.drawCircle(const Offset(12, 12), 8.2, _stroke(1.9));
    canvas.drawCircle(const Offset(12, 12), 4.6, _stroke(1.6));
    canvas.drawCircle(const Offset(12, 12), 1.9, _fill(accent));
  }

  void _drawCategory(Canvas canvas) {
    // Organic rounded tag badge with punch hole coin dot
    final tag = Path()
      ..moveTo(4.4, 10.8)
      ..lineTo(4.4, 6.2)
      ..quadraticBezierTo(4.4, 4.4, 6.2, 4.4)
      ..lineTo(11.2, 4.4)
      ..lineTo(19.6, 12.8)
      ..quadraticBezierTo(20.6, 13.8, 19.6, 14.8)
      ..lineTo(14.8, 19.6)
      ..quadraticBezierTo(13.8, 20.6, 12.8, 19.6)
      ..close();
    canvas.drawPath(tag, _stroke(1.9));
    canvas.drawCircle(const Offset(8.4, 8.4), 1.6, _fill(accent));
  }

  void _drawManualEdit(Canvas canvas) {
    // Rounded pad frame + clean diagonal stylus + coin dot
    final pad = Path()
      ..moveTo(13.2, 4.6)
      ..lineTo(6.4, 4.6)
      ..quadraticBezierTo(4.4, 4.6, 4.4, 6.6)
      ..lineTo(4.4, 17.6)
      ..quadraticBezierTo(4.4, 19.6, 6.4, 19.6)
      ..lineTo(17.4, 19.6)
      ..quadraticBezierTo(19.4, 19.6, 19.4, 17.6)
      ..lineTo(19.4, 11.4);
    canvas.drawPath(pad, _stroke(1.9));
    final pen = Path()
      ..moveTo(10.0, 14.0)
      ..lineTo(18.2, 5.8)
      ..lineTo(19.6, 7.2)
      ..lineTo(11.4, 15.4)
      ..lineTo(9.2, 16.0)
      ..close();
    canvas.drawPath(pen, _stroke(1.8));
    canvas.drawCircle(const Offset(8.0, 9.6), 1.4, _fill(accent));
  }

  void _drawNotifications(Canvas canvas) {
    // Rounded dome bell + bottom flare + accent coin notification dot
    final bell = Path()
      ..moveTo(6.4, 15.6)
      ..quadraticBezierTo(6.4, 6.8, 12.0, 6.2)
      ..quadraticBezierTo(17.6, 6.8, 17.6, 15.6)
      ..lineTo(19.4, 17.4)
      ..lineTo(4.6, 17.4)
      ..close();
    canvas.drawPath(bell, _stroke(1.9));
    // Clapper arc
    canvas.drawArc(
      const Rect.fromLTWH(10.0, 16.4, 4.0, 3.0),
      0.1,
      2.9,
      false,
      _stroke(1.8),
    );
    // Gold badge dot top-right
    canvas.drawCircle(const Offset(17.8, 6.2), 2.0, _fill(accent));
  }

  void _drawSync(Canvas canvas) {
    // Twin curved sync arcs with clean directional ticks + center coin dot
    final ring = Rect.fromCircle(center: const Offset(12, 12), radius: 7.4);
    canvas.drawArc(ring, -2.5, 2.2, false, _stroke(1.9));
    canvas.drawArc(ring, 0.65, 2.2, false, _stroke(1.9));
    // Arrow heads
    canvas.drawLine(
      const Offset(16.2, 6.4),
      const Offset(19.0, 7.0),
      _stroke(1.8),
    );
    canvas.drawLine(
      const Offset(18.0, 9.8),
      const Offset(19.0, 7.0),
      _stroke(1.8),
    );
    canvas.drawLine(
      const Offset(7.8, 17.6),
      const Offset(5.0, 17.0),
      _stroke(1.8),
    );
    canvas.drawLine(
      const Offset(6.0, 14.2),
      const Offset(5.0, 17.0),
      _stroke(1.8),
    );
    canvas.drawCircle(const Offset(12, 12), 2.1, _fill(accent));
  }

  void _drawSettings(Canvas canvas) {
    // CoinVlo octagonal notched ring with inner coin pivot
    final outer = Rect.fromCircle(center: const Offset(12, 12), radius: 7.6);
    canvas.drawArc(outer, 0.25, 1.15, false, _stroke(2.0));
    canvas.drawArc(outer, 1.82, 1.15, false, _stroke(2.0));
    canvas.drawArc(outer, 3.39, 1.15, false, _stroke(2.0));
    canvas.drawArc(outer, 4.96, 1.15, false, _stroke(2.0));
    canvas.drawCircle(const Offset(12, 12), 3.0, _stroke(1.8));
    canvas.drawCircle(const Offset(12, 12), 1.4, _fill(accent));
  }

  void _drawPdf(Canvas canvas) {
    // Rounded page with folded top-right dogear + horizontal statement rules
    final doc = Path()
      ..moveTo(6.6, 3.8)
      ..lineTo(14.4, 3.8)
      ..lineTo(18.6, 8.0)
      ..lineTo(18.6, 18.2)
      ..quadraticBezierTo(18.6, 20.2, 16.6, 20.2)
      ..lineTo(6.6, 20.2)
      ..quadraticBezierTo(4.6, 20.2, 4.6, 18.2)
      ..lineTo(4.6, 5.8)
      ..quadraticBezierTo(4.6, 3.8, 6.6, 3.8)
      ..close();
    canvas.drawPath(doc, _stroke(1.9));
    // Fold line + gold corner seal
    final fold = Path()
      ..moveTo(14.2, 3.8)
      ..lineTo(14.2, 8.2)
      ..lineTo(18.6, 8.2);
    canvas.drawPath(fold, _stroke(1.6));
    canvas.drawLine(
      const Offset(8.0, 12.0),
      const Offset(15.2, 12.0),
      _stroke(1.8),
    );
    canvas.drawLine(
      const Offset(8.0, 15.6),
      const Offset(13.2, 15.6),
      _stroke(1.8),
    );
    canvas.drawCircle(const Offset(8.8, 7.6), 1.4, _fill(accent));
  }

  void _drawScan(Canvas canvas) {
    // 4 crisp corner brackets + horizontal receipt beam + gold corner dot
    const c = 4.2;
    const e = 19.8;
    const arm = 4.0;
    // Top-left
    canvas.drawPath(
      Path()
        ..moveTo(c, c + arm)
        ..lineTo(c, c + 1.4)
        ..quadraticBezierTo(c, c, c + 1.4, c)
        ..lineTo(c + arm, c),
      _stroke(2.0),
    );
    // Top-right
    canvas.drawPath(
      Path()
        ..moveTo(e - arm, c)
        ..lineTo(e - 1.4, c)
        ..quadraticBezierTo(e, c, e, c + 1.4)
        ..lineTo(e, c + arm),
      _stroke(2.0),
    );
    // Bottom-left
    canvas.drawPath(
      Path()
        ..moveTo(c, e - arm)
        ..lineTo(c, e - 1.4)
        ..quadraticBezierTo(c, e, c + 1.4, e)
        ..lineTo(c + arm, e),
      _stroke(2.0),
    );
    // Bottom-right
    canvas.drawPath(
      Path()
        ..moveTo(e - arm, e)
        ..lineTo(e - 1.4, e)
        ..quadraticBezierTo(e, e, e, e - 1.4)
        ..lineTo(e, e - arm),
      _stroke(2.0),
    );
    // Horizontal scan beam + focus coin
    canvas.drawLine(
      const Offset(6.4, 12.0),
      const Offset(17.6, 12.0),
      _stroke(1.9, accent),
    );
    canvas.drawCircle(const Offset(12.0, 12.0), 1.5, _fill(accent));
  }

  void _drawInstallment(Canvas canvas) {
    // Stacked payment schedule card with split slice pills + gold coin dot
    final card = RRect.fromRectAndRadius(
      const Rect.fromLTWH(4.0, 5.2, 16.0, 14.0),
      const Radius.circular(3.6),
    );
    canvas.drawRRect(card, _stroke(1.9));
    canvas.drawLine(
      const Offset(4.2, 9.8),
      const Offset(19.8, 9.8),
      _stroke(1.6),
    );
    // Split monthly pill bars (1/3, 2/3, final gold beat)
    canvas.drawLine(
      const Offset(7.2, 13.6),
      const Offset(10.2, 13.6),
      _stroke(2.0),
    );
    canvas.drawLine(
      const Offset(12.4, 13.6),
      const Offset(16.8, 13.6),
      _stroke(2.0, accent),
    );
    canvas.drawLine(
      const Offset(7.2, 16.6),
      const Offset(12.0, 16.6),
      _stroke(1.7),
    );
    canvas.drawCircle(const Offset(16.4, 16.6), 1.3, _fill(accent));
  }

  void _drawIou(Canvas canvas) {
    // Two balanced opposing coin nodes connected by flowing V-bridge
    canvas.drawCircle(const Offset(7.2, 8.6), 2.5, _stroke(1.8));
    canvas.drawCircle(const Offset(16.8, 8.6), 2.5, _stroke(1.8, accent));
    final bridge = Path()
      ..moveTo(4.6, 16.4)
      ..quadraticBezierTo(8.2, 12.6, 12.0, 15.0)
      ..quadraticBezierTo(15.8, 17.4, 19.4, 13.6);
    canvas.drawPath(bridge, _stroke(2.0));
    canvas.drawCircle(const Offset(12.0, 15.0), 1.7, _fill(accent));
  }

  void _drawCsv(Canvas canvas) {
    // Ledger grid sheet + downward import tick with gold node
    final sheet = RRect.fromRectAndRadius(
      const Rect.fromLTWH(4.4, 4.0, 15.2, 16.0),
      const Radius.circular(3.6),
    );
    canvas.drawRRect(sheet, _stroke(1.9));
    canvas.drawLine(
      const Offset(4.8, 9.0),
      const Offset(19.2, 9.0),
      _stroke(1.6),
    );
    canvas.drawLine(
      const Offset(10.0, 9.0),
      const Offset(10.0, 19.6),
      _stroke(1.5),
    );
    canvas.drawLine(
      const Offset(4.8, 14.4),
      const Offset(19.2, 14.4),
      _stroke(1.5),
    );
    canvas.drawCircle(const Offset(15.4, 6.5), 1.3, _fill(accent));
  }

  void _drawMic(Canvas canvas) {
    // Rounded capsule + warm reception arc + pedestal foot
    final capsule = RRect.fromRectAndRadius(
      const Rect.fromLTWH(9.2, 3.8, 5.6, 9.4),
      const Radius.circular(2.8),
    );
    canvas.drawRRect(capsule, _stroke(1.9));
    final cradle = Rect.fromLTWH(6.4, 6.2, 11.2, 10.2);
    canvas.drawArc(cradle, 0.15, 2.84, false, _stroke(1.9));
    canvas.drawLine(
      const Offset(12.0, 16.4),
      const Offset(12.0, 20.0),
      _stroke(1.9),
    );
    canvas.drawLine(
      const Offset(8.8, 20.0),
      const Offset(15.2, 20.0),
      _stroke(1.9),
    );
    canvas.drawCircle(const Offset(12.0, 7.2), 1.2, _fill(accent));
  }

  void _drawCloud(Canvas canvas, {required bool online}) {
    // Soft geometric vault cloud with gold dot or offline slash
    final cloud = Path()
      ..moveTo(7.4, 17.6)
      ..lineTo(16.8, 17.6)
      ..cubicTo(19.8, 17.6, 20.6, 13.4, 17.6, 12.4)
      ..cubicTo(17.4, 8.2, 12.6, 6.8, 10.0, 9.4)
      ..cubicTo(6.6, 8.8, 4.4, 11.8, 5.0, 14.8)
      ..cubicTo(5.2, 16.6, 6.2, 17.6, 7.4, 17.6)
      ..close();
    canvas.drawPath(cloud, _stroke(1.9));
    if (online) {
      final check = Path()
        ..moveTo(9.4, 13.4)
        ..lineTo(11.3, 15.2)
        ..lineTo(15.0, 11.4);
      canvas.drawPath(check, _stroke(1.9, accent));
    } else {
      canvas.drawLine(
        const Offset(5.2, 5.4),
        const Offset(18.8, 19.0),
        _stroke(1.9, accent),
      );
    }
  }

  void _drawGroup(Canvas canvas) {
    // Twin overlapping arch figures + shared gold bond dot
    canvas.drawCircle(const Offset(9.2, 8.2), 2.7, _stroke(1.8));
    canvas.drawArc(
      const Rect.fromLTWH(4.0, 12.6, 10.4, 7.4),
      3.14,
      3.14,
      false,
      _stroke(1.9),
    );
    canvas.drawCircle(const Offset(15.8, 9.0), 2.2, _stroke(1.7, accent));
    canvas.drawArc(
      const Rect.fromLTWH(12.0, 13.2, 8.0, 6.4),
      3.9,
      2.3,
      false,
      _stroke(1.8, accent),
    );
  }

  void _drawPerson(Canvas canvas) {
    canvas.drawCircle(const Offset(12.0, 8.0), 3.2, _stroke(1.9));
    canvas.drawArc(
      const Rect.fromLTWH(5.6, 13.2, 12.8, 8.0),
      3.2,
      2.98,
      false,
      _stroke(1.9),
    );
    canvas.drawCircle(const Offset(16.6, 6.4), 1.3, _fill(accent));
  }

  void _drawTrend(Canvas canvas, {required bool up}) {
    final path = up
        ? (Path()
            ..moveTo(4.6, 16.8)
            ..lineTo(10.0, 11.4)
            ..lineTo(13.4, 14.2)
            ..lineTo(19.2, 7.8))
        : (Path()
            ..moveTo(4.6, 7.8)
            ..lineTo(10.0, 13.2)
            ..lineTo(13.4, 10.4)
            ..lineTo(19.2, 16.8));
    canvas.drawPath(path, _stroke(2.0));
    if (up) {
      canvas.drawLine(
        const Offset(14.8, 7.8),
        const Offset(19.2, 7.8),
        _stroke(2.0),
      );
      canvas.drawLine(
        const Offset(19.2, 7.8),
        const Offset(19.2, 12.2),
        _stroke(2.0),
      );
      canvas.drawCircle(const Offset(19.2, 7.8), 1.8, _fill(accent));
    } else {
      canvas.drawLine(
        const Offset(14.8, 16.8),
        const Offset(19.2, 16.8),
        _stroke(2.0),
      );
      canvas.drawLine(
        const Offset(19.2, 12.4),
        const Offset(19.2, 16.8),
        _stroke(2.0),
      );
      canvas.drawCircle(const Offset(19.2, 16.8), 1.8, _fill(accent));
    }
  }

  void _drawShield(Canvas canvas) {
    final shield = Path()
      ..moveTo(12.0, 3.8)
      ..lineTo(19.0, 6.8)
      ..lineTo(19.0, 12.0)
      ..cubicTo(19.0, 16.4, 15.8, 19.2, 12.0, 20.6)
      ..cubicTo(8.2, 19.2, 5.0, 16.4, 5.0, 12.0)
      ..lineTo(5.0, 6.8)
      ..close();
    canvas.drawPath(shield, _stroke(1.9));
    final check = Path()
      ..moveTo(9.0, 12.2)
      ..lineTo(11.1, 14.3)
      ..lineTo(15.2, 9.8);
    canvas.drawPath(check, _stroke(1.9, accent));
  }

  void _drawCalendar(Canvas canvas) {
    final box = RRect.fromRectAndRadius(
      const Rect.fromLTWH(4.4, 5.8, 15.2, 14.2),
      const Radius.circular(3.6),
    );
    canvas.drawRRect(box, _stroke(1.9));
    canvas.drawLine(
      const Offset(8.4, 3.8),
      const Offset(8.4, 7.2),
      _stroke(1.9),
    );
    canvas.drawLine(
      const Offset(15.6, 3.8),
      const Offset(15.6, 7.2),
      _stroke(1.9),
    );
    canvas.drawLine(
      const Offset(4.8, 10.4),
      const Offset(19.2, 10.4),
      _stroke(1.6),
    );
    canvas.drawCircle(const Offset(14.8, 15.0), 1.8, _fill(accent));
  }

  void _drawSearch(Canvas canvas) {
    canvas.drawCircle(const Offset(10.6, 10.6), 5.8, _stroke(1.9));
    canvas.drawLine(
      const Offset(14.8, 14.8),
      const Offset(19.6, 19.6),
      _stroke(2.1),
    );
    canvas.drawCircle(const Offset(10.6, 10.6), 1.5, _fill(accent));
  }

  void _drawUndo(Canvas canvas) {
    final arc = Path()
      ..moveTo(6.0, 9.6)
      ..lineTo(14.0, 9.6)
      ..cubicTo(17.8, 9.6, 19.4, 11.8, 19.4, 14.4)
      ..cubicTo(19.4, 17.2, 17.4, 19.0, 14.0, 19.0)
      ..lineTo(8.8, 19.0);
    canvas.drawPath(arc, _stroke(1.9));
    canvas.drawLine(
      const Offset(9.2, 6.2),
      const Offset(5.6, 9.6),
      _stroke(1.9),
    );
    canvas.drawLine(
      const Offset(9.2, 13.0),
      const Offset(5.6, 9.6),
      _stroke(1.9),
    );
    canvas.drawCircle(const Offset(14.2, 14.3), 1.4, _fill(accent));
  }

  void _drawTrash(Canvas canvas) {
    canvas.drawLine(
      const Offset(5.2, 7.0),
      const Offset(18.8, 7.0),
      _stroke(1.9),
    );
    canvas.drawArc(
      const Rect.fromLTWH(9.2, 4.0, 5.6, 4.0),
      3.14,
      3.14,
      false,
      _stroke(1.7),
    );
    final bin = Path()
      ..moveTo(6.8, 7.2)
      ..lineTo(7.8, 18.6)
      ..quadraticBezierTo(8.0, 20.0, 9.4, 20.0)
      ..lineTo(14.6, 20.0)
      ..quadraticBezierTo(16.0, 20.0, 16.2, 18.6)
      ..lineTo(17.2, 7.2);
    canvas.drawPath(bin, _stroke(1.9));
    canvas.drawLine(
      const Offset(10.2, 10.6),
      const Offset(10.5, 16.6),
      _stroke(1.6),
    );
    canvas.drawLine(
      const Offset(13.8, 10.6),
      const Offset(13.5, 16.6),
      _stroke(1.6, accent),
    );
  }

  void _drawSparkles(Canvas canvas) {
    final star = Path()
      ..moveTo(11.0, 4.2)
      ..quadraticBezierTo(11.4, 11.0, 17.8, 11.4)
      ..quadraticBezierTo(11.4, 11.8, 11.0, 18.6)
      ..quadraticBezierTo(10.6, 11.8, 4.2, 11.4)
      ..quadraticBezierTo(10.6, 11.0, 11.0, 4.2)
      ..close();
    canvas.drawPath(star, _stroke(1.9));
    canvas.drawCircle(const Offset(18.0, 6.0), 1.7, _fill(accent));
    canvas.drawCircle(const Offset(17.8, 17.6), 1.3, _fill(accent));
  }

  void _drawShare(Canvas canvas) {
    final tray = Path()
      ..moveTo(5.0, 14.0)
      ..lineTo(5.0, 18.0)
      ..quadraticBezierTo(5.0, 19.8, 6.8, 19.8)
      ..lineTo(17.2, 19.8)
      ..quadraticBezierTo(19.0, 19.8, 19.0, 18.0)
      ..lineTo(19.0, 14.0);
    canvas.drawPath(tray, _stroke(1.9));
    canvas.drawLine(
      const Offset(12.0, 14.4),
      const Offset(12.0, 4.8),
      _stroke(2.0),
    );
    canvas.drawLine(
      const Offset(8.4, 8.2),
      const Offset(12.0, 4.6),
      _stroke(2.0),
    );
    canvas.drawLine(
      const Offset(15.6, 8.2),
      const Offset(12.0, 4.6),
      _stroke(2.0),
    );
    canvas.drawCircle(const Offset(12.0, 4.6), 1.5, _fill(accent));
  }

  @override
  bool shouldRepaint(covariant _CoinVloIconPainter oldDelegate) =>
      oldDelegate.kind != kind ||
      oldDelegate.color != color ||
      oldDelegate.accent != accent ||
      oldDelegate.selected != selected ||
      oldDelegate.surfaceColor != surfaceColor;
}
