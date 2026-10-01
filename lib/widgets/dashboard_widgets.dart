import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../services/dashboard_api.dart';
import '../theme/app_colors.dart';

/// Shared dashboard UI ported from finora-web card/empty/chart styles.

Color toneColor(String tone) {
  switch (tone) {
    case 'green':
      return AppColors.success;
    case 'red':
      return AppColors.danger;
    case 'orange':
      return AppColors.warning;
    case 'blue':
    default:
      return AppColors.info;
  }
}

Color toneSoft(String tone) {
  switch (tone) {
    case 'green':
      return AppColors.successSoft;
    case 'red':
      return AppColors.dangerSoft;
    case 'orange':
      return AppColors.warningSoft;
    case 'blue':
    default:
      return AppColors.infoSoft;
  }
}

TextStyle ink(double size, {FontWeight weight = FontWeight.w400}) =>
    GoogleFonts.dmSans(
      fontSize: size,
      fontWeight: weight,
      color: AppColors.ink,
    );

TextStyle muted(double size, {FontWeight weight = FontWeight.w400}) =>
    GoogleFonts.dmSans(
      fontSize: size,
      fontWeight: weight,
      color: AppColors.muted,
    );

IconData categoryIcon(String? name) {
  final key = name?.trim().toLowerCase().replaceAll('_', '-');
  if (key == null || key.isEmpty) return Icons.category_outlined;
  return _iconMap[key] ?? Icons.category_outlined;
}

const Map<String, IconData> _iconMap = {
  'utensils-crossed': Icons.restaurant_menu,
  'more-horizontal': Icons.more_horiz,
  'shopping-bag': Icons.shopping_bag,
  'package': Icons.inventory_2_outlined,
  'shopping-cart': Icons.shopping_cart_outlined,
  'car': Icons.directions_car,
  'compass': Icons.explore_outlined,
  'route': Icons.alt_route,
  'receipt': Icons.receipt_long,
  'receipt-text': Icons.article_outlined,
  'plug': Icons.electrical_services,
  'house-plug': Icons.home_work_outlined,
  'badge-indian-rupee': Icons.payments_outlined,
  'wallet-cards': Icons.account_balance_wallet_outlined,
  'id-card': Icons.badge_outlined,
  'film': Icons.movie,
  'popcorn': Icons.local_movies_outlined,
  'heart-pulse': Icons.favorite,
  'first-aid': Icons.medical_services_outlined,
  'stethoscope': Icons.health_and_safety_outlined,
  'pill': Icons.medication_outlined,
  'dumbbell': Icons.fitness_center,
  'graduation-cap': Icons.school,
  'notebook-tabs': Icons.menu_book_outlined,
  'school': Icons.account_balance_outlined,
  'laptop': Icons.laptop_mac,
  'book-open': Icons.auto_stories_outlined,
  'home': Icons.home,
  'key-round': Icons.key_outlined,
  'credit-card': Icons.credit_card,
  'hand-coins': Icons.volunteer_activism_outlined,
  'landmark': Icons.account_balance,
  'umbrella': Icons.umbrella_outlined,
  'file-text': Icons.description_outlined,
  'trending-up': Icons.trending_up,
  'chart-spline': Icons.show_chart,
  'chart-candlestick': Icons.stacked_line_chart,
  'chart-no-axes-combined': Icons.query_stats,
  'vault': Icons.savings_outlined,
  'piggy-bank': Icons.savings,
  'shield': Icons.shield,
  'gift': Icons.card_giftcard,
  'heart-handshake': Icons.handshake_outlined,
  'badge-gift': Icons.redeem_outlined,
  'plane': Icons.flight,
  'plane-takeoff': Icons.flight_takeoff,
  'train-front': Icons.train_outlined,
  'bed-double': Icons.hotel_outlined,
  'car-key-round': Icons.car_rental,
  'camera': Icons.photo_camera_outlined,
  'passport': Icons.airplane_ticket_outlined,
  'shield-check': Icons.verified_user_outlined,
  'ticket-check': Icons.confirmation_number_outlined,
  'luggage': Icons.luggage,
  'help-circle': Icons.help_outline,
  'layout-grid': Icons.grid_view_outlined,
  'shapes': Icons.category_outlined,
  'banknote': Icons.payments_outlined,
  'badge-dollar-sign': Icons.monetization_on_outlined,
  'badge-percent': Icons.trending_down,
  '📉': Icons.trending_down,
  'circle-dollar-sign': Icons.paid_outlined,
  'badge-help': Icons.help_center_outlined,
  'badge-plus': Icons.add_card_outlined,
  'briefcase': Icons.business,
  'briefcase-business': Icons.business_center_outlined,
  'file-question': Icons.contact_support_outlined,
  'laptop-minimal': Icons.computer_outlined,
  'coins': Icons.attach_money,
  'rotate-ccw': Icons.replay,
  'hand-holding-heart': Icons.handshake,
  'chef-hat': Icons.restaurant,
  'bike': Icons.two_wheeler,
  'shirt': Icons.checkroom,
  'monitor-smartphone': Icons.devices_outlined,
  'sparkles': Icons.auto_awesome,
  'fuel': Icons.local_gas_station,
  'bus': Icons.directions_bus,
  'taxi': Icons.local_taxi,
  'wrench': Icons.build_outlined,
  'zap': Icons.bolt,
  'droplets': Icons.water_drop_outlined,
  'flame': Icons.local_fire_department_outlined,
  'wifi': Icons.wifi,
  'smartphone': Icons.smartphone,
  'hammer': Icons.handyman_outlined,
  'party-popper': Icons.celebration_outlined,
  'store': Icons.storefront_outlined,
  'percent': Icons.percent,
};

class FinCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final bool showShadow;

  const FinCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.showShadow = true,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: AppRadii.card,
        border: Border.all(color: AppColors.cardBorder),
        boxShadow: showShadow
            ? const [
                BoxShadow(
                  color: Color(0x14102A43),
                  blurRadius: 16,
                  offset: Offset(0, 5),
                ),
              ]
            : null,
      ),
      child: child,
    );
  }
}

class CardTitleRow extends StatelessWidget {
  final String title;
  final String? subtitle;
  final String? linkLabel;
  final VoidCallback? onLink;

  const CardTitleRow({
    super.key,
    required this.title,
    this.subtitle,
    this.linkLabel,
    this.onLink,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.dmSans(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: AppColors.ink,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 4),
                  Text(subtitle!, style: muted(12)),
                ],
              ],
            ),
          ),
          if (linkLabel != null)
            TextButton(
              onPressed: onLink,
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 48),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                tapTargetSize: MaterialTapTargetSize.padded,
              ),
              child: Text(
                linkLabel!,
                style: GoogleFonts.dmSans(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.primary,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Mirrors `.dashboard-empty-state` (+ `.compact`).
class DashboardEmpty extends StatelessWidget {
  final IconData icon;
  final String title;
  final String description;
  final String? actionLabel;
  final VoidCallback? onAction;
  final String? secondaryActionLabel;
  final VoidCallback? onSecondaryAction;
  final bool compact;

  const DashboardEmpty({
    super.key,
    required this.icon,
    required this.title,
    required this.description,
    this.actionLabel,
    this.onAction,
    this.secondaryActionLabel,
    this.onSecondaryAction,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final iconBox = Container(
      width: compact ? 34 : 42,
      height: compact ? 34 : 42,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: AppRadii.card,
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.1)),
        gradient: const LinearGradient(
          colors: [Color(0xFFF4F1FF), Color(0xFFEBE7FF)],
        ),
        boxShadow: compact
            ? null
            : [
                const BoxShadow(
                  color: Color(0x1A6C5CE7),
                  blurRadius: 22,
                  offset: Offset(0, 8),
                ),
              ],
      ),
      child: Icon(icon, size: compact ? 18 : 22, color: AppColors.primary),
    );

    final copy = Column(
      crossAxisAlignment: compact
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          style: GoogleFonts.dmSans(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: AppColors.ink,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          description,
          textAlign: compact ? TextAlign.left : TextAlign.center,
          style: GoogleFonts.dmSans(
            fontSize: 12,
            height: 1.4,
            color: AppColors.muted,
          ),
        ),
      ],
    );

    final action = actionLabel != null && onAction != null
        ? Padding(
            padding: EdgeInsets.only(top: compact ? 2 : 10),
            child: Wrap(
              alignment: compact ? WrapAlignment.start : WrapAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                TextButton(onPressed: onAction, child: Text('$actionLabel →')),
                if (secondaryActionLabel != null && onSecondaryAction != null)
                  TextButton(
                    onPressed: onSecondaryAction,
                    child: Text(secondaryActionLabel!),
                  ),
              ],
            ),
          )
        : const SizedBox.shrink();

    if (compact) {
      return Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            iconBox,
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [copy, action],
              ),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [iconBox, const SizedBox(height: 10), copy, action],
      ),
    );
  }
}

class ProgressTrack extends StatelessWidget {
  final double fraction; // 0..1
  final Color fill;
  final double height;

  const ProgressTrack({
    super.key,
    required this.fraction,
    required this.fill,
    this.height = 8,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: AppRadii.pill,
      child: Container(
        height: height,
        color: const Color(0xFFF0F1F5),
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: fraction.clamp(0, 1).toDouble(),
          child: Container(
            decoration: BoxDecoration(color: fill, borderRadius: AppRadii.pill),
          ),
        ),
      ),
    );
  }
}

/// Responsive grid that stretches items like CSS
/// `repeat(auto-fit, minmax(...))`.
class ResponsiveGrid extends StatelessWidget {
  final List<Widget> children;
  final double minItemWidth;
  final int maxColumns;
  final double gap;

  const ResponsiveGrid({
    super.key,
    required this.children,
    required this.minItemWidth,
    this.maxColumns = 99,
    this.gap = 16,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        var columns = ((constraints.maxWidth + gap) / (minItemWidth + gap))
            .floor();
        columns = columns.clamp(1, maxColumns);
        if (children.length < columns) columns = children.length;
        final rows = <Widget>[];
        for (var i = 0; i < children.length; i += columns) {
          final slice = children.sublist(
            i,
            (i + columns).clamp(0, children.length),
          );
          rows.add(
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var j = 0; j < slice.length; j++) ...[
                  Expanded(child: slice[j]),
                  if (j != slice.length - 1) SizedBox(width: gap),
                ],
                // Pad short final rows so widths stay aligned.
                for (var j = slice.length; j < columns; j++) ...[
                  SizedBox(width: gap),
                  const Expanded(child: SizedBox.shrink()),
                ],
              ],
            ),
          );
          if (i + columns < children.length) rows.add(SizedBox(height: gap));
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: rows,
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Sparkline (mirrors MiniSparkline SVG)
// ---------------------------------------------------------------------------

class Sparkline extends StatelessWidget {
  final List<double> values;
  final String tone;

  const Sparkline({super.key, required this.values, required this.tone});

  @override
  Widget build(BuildContext context) {
    if (values.isEmpty) return const SizedBox(height: 36);
    return SizedBox(
      height: 36,
      width: double.infinity,
      child: CustomPaint(painter: _SparklinePainter(values, toneColor(tone))),
    );
  }
}

class _SparklinePainter extends CustomPainter {
  final List<double> values;
  final Color color;

  _SparklinePainter(this.values, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final maxV = values.fold<double>(1, (m, v) => v > m ? v : m);
    final minV = values.fold<double>(0, (m, v) => v < m ? v : m);
    final range = (maxV - minV) == 0 ? 1 : (maxV - minV);

    Offset point(int i) {
      final x = values.length == 1
          ? size.width / 2
          : i * size.width / (values.length - 1);
      final y = size.height - ((values[i] - minV) / range) * size.height;
      // Keep the stroke inside the box.
      return Offset(x, y.clamp(2, size.height - 2));
    }

    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final p = point(i);
      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }

    final fill = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0.22), color.withValues(alpha: 0)],
        ).createShader(Rect.fromLTWH(0, 0, size.width, size.height)),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant _SparklinePainter old) =>
      old.values != values || old.color != color;
}

// ---------------------------------------------------------------------------
// Expense chart (mirrors ExpenseChart in Charts.tsx: dual area-line chart
// with nice axis, dashed gridlines and a hover/tap tooltip)
// ---------------------------------------------------------------------------

class ExpenseChart extends StatefulWidget {
  final List<ExpenseOverviewPoint> points;

  const ExpenseChart({super.key, required this.points});

  @override
  State<ExpenseChart> createState() => _ExpenseChartState();
}

class _ExpenseChartState extends State<ExpenseChart> {
  int? _activeIdx;

  void _resolveHover(Offset localPosition, BoxConstraints constraints) {
    final width = constraints.maxWidth;
    final geom = _chartGeometry(width, widget.points.length);
    if (!geom.valid) {
      if (_activeIdx != null) setState(() => _activeIdx = null);
      return;
    }
    final dx = localPosition.dx;
    int? idx;
    if (dx >= geom.xStart - 16 && dx <= geom.xEnd + 16) {
      if (widget.points.length <= 1) {
        idx = 0;
      } else {
        idx =
            (((dx - geom.xStart) / (geom.xEnd - geom.xStart)) *
                    (widget.points.length - 1))
                .round()
                .clamp(0, widget.points.length - 1);
      }
    }
    if (idx != _activeIdx) setState(() => _activeIdx = idx);
  }

  @override
  Widget build(BuildContext context) {
    final totalIncome = widget.points.fold<double>(
      0,
      (total, point) => total + point.income,
    );
    final totalExpenses = widget.points.fold<double>(
      0,
      (total, point) => total + point.expenses,
    );
    return SizedBox(
      height: 240,
      width: double.infinity,
      child: Semantics(
        label:
            'Income and expense chart with ${widget.points.length} periods. '
            'Total income ${totalIncome.toStringAsFixed(0)}. '
            'Total expenses ${totalExpenses.toStringAsFixed(0)}.',
        image: true,
        child: ExcludeSemantics(
          child: LayoutBuilder(
            builder: (context, constraints) => MouseRegion(
              onHover: (e) => _resolveHover(e.localPosition, constraints),
              onExit: (_) {
                if (_activeIdx != null) setState(() => _activeIdx = null);
              },
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => _resolveHover(d.localPosition, constraints),
                onPanUpdate: (d) => _resolveHover(d.localPosition, constraints),
                onPanEnd: (_) {
                  if (_activeIdx != null) setState(() => _activeIdx = null);
                },
                child: CustomPaint(
                  painter: _ExpenseChartPainter(widget.points, _activeIdx),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ChartGeometry {
  final double left;
  final double top;
  final double bottom;
  final double xStart;
  final double xEnd;
  final bool valid;

  const _ChartGeometry({
    required this.left,
    required this.top,
    required this.bottom,
    required this.xStart,
    required this.xEnd,
    required this.valid,
  });
}

_ChartGeometry _chartGeometry(double width, int count) {
  const left = 46.0;
  const right = 6.0;
  const top = 10.0;
  const bottomPad = 26.0;
  const height = 240.0;
  final bottom = height - bottomPad;
  final xStart = left + 4;
  final xEnd = width - right - 2;
  return _ChartGeometry(
    left: left,
    top: top,
    bottom: bottom,
    xStart: xStart,
    xEnd: xEnd,
    valid: xEnd > xStart && count > 0,
  );
}

double _niceMax(double max) {
  if (max <= 0 || !max.isFinite) return 100;
  final magnitude = math
      .pow(10, (math.log(max) / math.ln10).floor())
      .toDouble();
  final n = max / magnitude;
  final step = n <= 1
      ? 1
      : n <= 2
      ? 2
      : n <= 5
      ? 5
      : 10;
  return (step * magnitude).toDouble();
}

void _drawDashedLine(Canvas canvas, Offset from, Offset to, Paint paint) {
  const dash = 3.0;
  const gap = 3.0;
  final total = (to - from).distance;
  var drawn = 0.0;
  final dir = (to - from) / total;
  while (drawn < total) {
    final end = (drawn + dash).clamp(0, total).toDouble();
    canvas.drawLine(from + dir * drawn, from + dir * end, paint);
    drawn += dash + gap;
  }
}

void _paintLabel(
  Canvas canvas,
  String text,
  Offset at, {
  double size = 10,
  Color color = const Color(0xFFA0A4B8),
  TextAlign align = TextAlign.left,
  FontWeight weight = FontWeight.w400,
}) {
  final tp = TextPainter(
    text: TextSpan(
      text: text,
      style: GoogleFonts.dmSans(
        fontSize: size,
        color: color,
        fontWeight: weight,
      ),
    ),
    textDirection: TextDirection.ltr,
    textAlign: align,
  )..layout();
  var dx = at.dx;
  if (align == TextAlign.center) dx -= tp.width / 2;
  canvas.save();
  canvas.translate(dx, at.dy);
  tp.paint(canvas, Offset.zero);
  canvas.restore();
}

class _ExpenseChartPainter extends CustomPainter {
  final List<ExpenseOverviewPoint> points;
  final int? activeIdx;

  _ExpenseChartPainter(this.points, this.activeIdx);

  @override
  void paint(Canvas canvas, Size size) {
    const height = 240.0;
    final geom = _chartGeometry(size.width, points.length);
    if (!geom.valid) return;

    double maxV = 0;
    for (final p in points) {
      if (p.income > maxV) maxV = p.income;
      if (p.expenses > maxV) maxV = p.expenses;
    }
    final maxY = _niceMax(maxV);

    double yFor(double v) {
      final t = (v / maxY).clamp(0, 1).toDouble();
      return geom.bottom - t * (geom.bottom - geom.top);
    }

    double xForIdx(int idx) {
      if (points.length <= 1) return (geom.xStart + geom.xEnd) / 2;
      return geom.xStart +
          (idx / (points.length - 1)) * (geom.xEnd - geom.xStart);
    }

    // Y ticks + dashed gridlines.
    final gridPaint = Paint()
      ..color = const Color(0xFFF1F2F8)
      ..strokeWidth = 1;
    for (var i = 0; i <= 4; i++) {
      final v = maxY * (4 - i) / 4;
      final y = geom.top + ((geom.bottom - geom.top) * i) / 4;
      _paintLabel(canvas, formatAxisValue(v), Offset(0, y - 6));
      _drawDashedLine(
        canvas,
        Offset(geom.left, y),
        Offset(size.width, y),
        gridPaint,
      );
    }

    Path linePath(List<double> values) {
      final path = Path();
      for (var i = 0; i < values.length; i++) {
        final p = Offset(xForIdx(i), yFor(values[i]));
        if (i == 0) {
          path.moveTo(p.dx, p.dy);
        } else {
          path.lineTo(p.dx, p.dy);
        }
      }
      return path;
    }

    final incomes = points.map((p) => p.income).toList();
    final expenses = points.map((p) => p.expenses).toList();

    if (points.length > 1) {
      final incomeArea = Path.from(linePath(incomes))
        ..lineTo(geom.xEnd, geom.bottom)
        ..lineTo(geom.xStart, geom.bottom)
        ..close();
      canvas.drawPath(
        incomeArea,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              AppColors.success.withValues(alpha: 0.16),
              AppColors.success.withValues(alpha: 0),
            ],
          ).createShader(Rect.fromLTWH(0, geom.top, size.width, geom.bottom)),
      );
      final expenseArea = Path.from(linePath(expenses))
        ..lineTo(geom.xEnd, geom.bottom)
        ..lineTo(geom.xStart, geom.bottom)
        ..close();
      canvas.drawPath(
        expenseArea,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              AppColors.danger.withValues(alpha: 0.12),
              AppColors.danger.withValues(alpha: 0),
            ],
          ).createShader(Rect.fromLTWH(0, geom.top, size.width, geom.bottom)),
      );
    }

    final linePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.75
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(linePath(incomes), linePaint..color = AppColors.success);
    canvas.drawPath(linePath(expenses), linePaint..color = AppColors.danger);

    if (points.length == 1) {
      final cx = xForIdx(0);
      canvas.drawCircle(
        Offset(cx, yFor(points[0].income)),
        4,
        Paint()..color = AppColors.success,
      );
      canvas.drawCircle(
        Offset(cx, yFor(points[0].expenses)),
        4,
        Paint()..color = AppColors.danger,
      );
    }

    // Active crosshair + tooltip (mirrors web hover).
    if (activeIdx != null && activeIdx! >= 0 && activeIdx! < points.length) {
      final active = points[activeIdx!];
      final ax = xForIdx(activeIdx!);
      final incomeY = yFor(active.income);
      final expenseY = yFor(active.expenses);
      canvas.drawLine(
        Offset(ax, geom.top),
        Offset(ax, geom.bottom),
        Paint()..color = AppColors.line,
      );
      for (final entry in [
        (incomeY, AppColors.success),
        (expenseY, AppColors.danger),
      ]) {
        canvas.drawCircle(
          Offset(ax, entry.$1),
          5,
          Paint()..color = Colors.white,
        );
        canvas.drawCircle(Offset(ax, entry.$1), 3.5, Paint()..color = entry.$2);
      }

      const boxW = 150.0;
      const boxH = 62.0;
      var bx = ax + 10;
      if (bx + boxW > size.width - 10) bx = ax - boxW - 10;
      bx = bx.clamp(4, (size.width - boxW - 4).clamp(4, size.width)).toDouble();
      final yAnchor = incomeY < expenseY ? incomeY : expenseY;
      var by = (yAnchor - boxH - 10).clamp(4, height).toDouble();
      if (by + boxH > height - 8) by = height - boxH - 8;
      canvas.drawRRect(
        RRect.fromLTRBR(bx, by, bx + boxW, by + boxH, AppRadii.compactRadius),
        Paint()..color = Colors.white,
      );
      canvas.drawRRect(
        RRect.fromLTRBR(bx, by, bx + boxW, by + boxH, AppRadii.compactRadius),
        Paint()
          ..color = AppColors.line
          ..style = PaintingStyle.stroke,
      );
      _paintLabel(
        canvas,
        formatShortDate(active.date),
        Offset(bx + 10, by + 8),
      );
      canvas.drawCircle(
        Offset(bx + 14, by + 34),
        3,
        Paint()..color = AppColors.danger,
      );
      _paintLabel(
        canvas,
        'Expenses ${formatCurrency(active.expenses)}',
        Offset(bx + 22, by + 29),
        color: AppColors.ink,
      );
      canvas.drawCircle(
        Offset(bx + 14, by + 50),
        3,
        Paint()..color = AppColors.success,
      );
      _paintLabel(
        canvas,
        'Income ${formatCurrency(active.income)}',
        Offset(bx + 22, by + 45),
        color: AppColors.ink,
      );
    }

    // X ticks (up to 5, like web).
    final ticks = points.length <= 1 ? 1 : points.length.clamp(1, 5);
    for (var i = 0; i < ticks; i++) {
      final idx = points.length <= 1
          ? 0
          : ((i * (points.length - 1)) / (ticks - 1)).round();
      _paintLabel(
        canvas,
        formatShortDate(points[idx].date),
        Offset(xForIdx(idx), height - 20),
        align: TextAlign.center,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ExpenseChartPainter old) =>
      old.points != points || old.activeIdx != activeIdx;
}

// ---------------------------------------------------------------------------
// Category donut (mirrors CategoryBreakdownChart)
// ---------------------------------------------------------------------------

class CategoryDonut extends StatelessWidget {
  final List<CategoryItem> items;
  final double total;
  final double size;

  const CategoryDonut({
    super.key,
    required this.items,
    required this.total,
    this.size = 160,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(size: Size(size, size), painter: _DonutPainter(items)),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                formatCurrency(total),
                style: GoogleFonts.dmSans(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                ),
              ),
              Text('total', style: muted(12)),
            ],
          ),
        ],
      ),
    );
  }
}

class _DonutPainter extends CustomPainter {
  final List<CategoryItem> items;

  _DonutPainter(this.items);

  @override
  void paint(Canvas canvas, Size size) {
    final total = items.fold<double>(0, (s, e) => s + e.amount);
    final rect = Rect.fromLTWH(8, 8, size.width - 16, size.height - 16);
    if (total <= 0) {
      canvas.drawArc(
        rect,
        0,
        6.2832,
        false,
        Paint()
          ..color = AppColors.line
          ..style = PaintingStyle.stroke
          ..strokeWidth = 18,
      );
      return;
    }
    var start = -1.5708;
    for (final item in items) {
      final sweep = (item.amount / total) * 6.2832;
      canvas.drawArc(
        rect,
        start,
        sweep - 0.04,
        false,
        Paint()
          ..color = Color(item.colorValue)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 18
          ..strokeCap = StrokeCap.butt,
      );
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter old) => old.items != items;
}

// ---------------------------------------------------------------------------
// Health ring (mirrors .dashboard-health-ring conic gradient)
// ---------------------------------------------------------------------------

class HealthRing extends StatelessWidget {
  final double? score;
  final double size;
  final Color color;

  const HealthRing({
    super.key,
    required this.score,
    this.size = 54,
    this.color = AppColors.info,
  });

  @override
  Widget build(BuildContext context) => Semantics(
    label: score == null
        ? 'Health score unavailable'
        : 'Health score ${score!.round()} out of 100',
    child: SizedBox.square(
      dimension: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          SizedBox.expand(
            child: CircularProgressIndicator(
              value: ((score ?? 0) / 100).clamp(0, 1),
              strokeWidth: size * .09,
              strokeCap: StrokeCap.round,
              color: color,
              backgroundColor: color.withValues(alpha: .12),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                score == null ? '—' : '${score!.round()}',
                style: GoogleFonts.dmSans(
                  fontSize: size * .3,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
