import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../theme/app_colors.dart';
import '../widgets/app_shell.dart';

class ComingSoonFeature {
  final String title;
  final String subtitle;
  final String selectedId;
  final String eyebrow;
  final String headline;
  final String description;
  final IconData icon;
  final Color accent;
  final Color accentSoft;
  final List<ComingSoonCapability> capabilities;
  final Widget preview;
  final String actionLabel;
  final String actionRoute;

  const ComingSoonFeature({
    required this.title,
    required this.subtitle,
    required this.selectedId,
    required this.eyebrow,
    required this.headline,
    required this.description,
    required this.icon,
    required this.accent,
    required this.accentSoft,
    required this.capabilities,
    required this.preview,
    required this.actionLabel,
    required this.actionRoute,
  });
}

class ComingSoonCapability {
  final IconData icon;
  final String title;
  final String description;

  const ComingSoonCapability({
    required this.icon,
    required this.title,
    required this.description,
  });
}

class FeatureComingSoonPage extends StatelessWidget {
  final ComingSoonFeature feature;

  const FeatureComingSoonPage({super.key, required this.feature});

  @override
  Widget build(BuildContext context) {
    return AppShell(
      title: feature.title,
      sub: feature.subtitle,
      selectedId: feature.selectedId,
      body: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          padding: const EdgeInsets.only(top: 8, bottom: 104),
          child: Column(
            children: [
              _Hero(feature: feature),
              const SizedBox(height: 18),
              _CapabilityGrid(
                capabilities: feature.capabilities,
                maxWidth: constraints.maxWidth,
              ),
              const SizedBox(height: 18),
              _MeanwhileCard(feature: feature),
            ],
          ),
        ),
      ),
    );
  }
}

class _Hero extends StatelessWidget {
  final ComingSoonFeature feature;

  const _Hero({required this.feature});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 760;
        final copy = _HeroCopy(feature: feature, centered: !wide);
        final preview = _PreviewFrame(feature: feature);

        return Container(
          width: double.infinity,
          padding: EdgeInsets.all(wide ? 34 : 22),
          decoration: BoxDecoration(
            borderRadius: AppRadii.pagePanel,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Colors.white, feature.accentSoft],
            ),
            border: Border.all(color: feature.accent.withValues(alpha: 0.16)),
            boxShadow: [
              BoxShadow(
                color: feature.accent.withValues(alpha: 0.09),
                blurRadius: 28,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: Stack(
            children: [
              Positioned(
                right: -70,
                top: -90,
                child: _Glow(color: feature.accent, size: 230),
              ),
              Positioned(
                left: -90,
                bottom: -120,
                child: _Glow(color: feature.accent, size: 210),
              ),
              if (wide)
                Row(
                  children: [
                    Expanded(flex: 9, child: copy),
                    const SizedBox(width: 36),
                    Expanded(flex: 8, child: preview),
                  ],
                )
              else
                Column(children: [copy, const SizedBox(height: 28), preview]),
            ],
          ),
        );
      },
    );
  }
}

class _HeroCopy extends StatelessWidget {
  final ComingSoonFeature feature;
  final bool centered;

  const _HeroCopy({required this.feature, required this.centered});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: centered
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.78),
            borderRadius: AppRadii.pill,
            border: Border.all(color: feature.accent.withValues(alpha: 0.2)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: feature.accent,
                  shape: BoxShape.circle,
                  boxShadow: [BoxShadow(color: feature.accent, blurRadius: 8)],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                feature.eyebrow.toUpperCase(),
                style: GoogleFonts.dmSans(
                  color: AppColors.primaryStrong,
                  fontSize: AppTextSizes.small,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.1,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Text(
          feature.headline,
          textAlign: centered ? TextAlign.center : TextAlign.left,
          style: GoogleFonts.dmSans(
            color: AppColors.ink,
            fontSize: centered ? AppTextSizes.displayLarge : AppTextSizes.hero,
            height: 1.08,
            letterSpacing: -1.4,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 14),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 510),
          child: Text(
            feature.description,
            textAlign: centered ? TextAlign.center : TextAlign.left,
            style: GoogleFonts.dmSans(
              color: AppColors.bodyText,
              fontSize: AppTextSizes.body,
              height: 1.65,
            ),
          ),
        ),
        const SizedBox(height: 22),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.auto_awesome_rounded, size: 17, color: feature.accent),
            const SizedBox(width: 8),
            Text(
              'Thoughtfully designed. Arriving soon.',
              style: textStyle(
                AppTextSizes.small,
                weight: FontWeight.w600,
                color: AppColors.bodyText,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _PreviewFrame extends StatelessWidget {
  final ComingSoonFeature feature;

  const _PreviewFrame({required this.feature});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.72),
        borderRadius: AppRadii.card,
        border: Border.all(color: feature.accent.withValues(alpha: 0.18)),
      ),
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: AppColors.surfaceSubtle,
          borderRadius: AppRadii.card,
        ),
        child: feature.preview,
      ),
    );
  }
}

class _Glow extends StatelessWidget {
  final Color color;
  final double size;

  const _Glow({required this.color, required this.size});

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color.withValues(alpha: 0.12),
      ),
    ),
  );
}

class _CapabilityGrid extends StatelessWidget {
  final List<ComingSoonCapability> capabilities;
  final double maxWidth;

  const _CapabilityGrid({required this.capabilities, required this.maxWidth});

  @override
  Widget build(BuildContext context) {
    final columns = maxWidth >= 900
        ? 3
        : maxWidth >= 560
        ? 2
        : 1;
    const gap = 12.0;
    final width = (maxWidth - gap * (columns - 1)) / columns;
    return Wrap(
      spacing: gap,
      runSpacing: gap,
      children: [
        for (final item in capabilities)
          SizedBox(
            width: width,
            child: _CapabilityCard(item: item),
          ),
      ],
    );
  }
}

class _CapabilityCard extends StatelessWidget {
  final ComingSoonCapability item;

  const _CapabilityCard({required this.item});

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 150),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: AppRadii.card,
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 42,
            height: 42,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppColors.primarySoft,
              borderRadius: AppRadii.card,
            ),
            child: Icon(item.icon, color: AppColors.primary, size: 21),
          ),
          const SizedBox(height: 14),
          Text(
            item.title,
            style: textStyle(
              AppTextSizes.body,
              weight: FontWeight.w700,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            item.description,
            style: GoogleFonts.dmSans(
              color: AppColors.muted,
              fontSize: AppTextSizes.small,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }
}

class _MeanwhileCard extends StatelessWidget {
  final ComingSoonFeature feature;

  const _MeanwhileCard({required this.feature});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 560;
        final message = Row(
          children: [
            Container(
              width: 46,
              height: 46,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: AppRadii.card,
              ),
              child: Icon(feature.icon, color: feature.accent),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Keep building your financial picture',
                    style: textStyle(
                      AppTextSizes.body,
                      weight: FontWeight.w700,
                      color: AppColors.ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'The data you add today will make this feature more useful when it arrives.',
                    style: GoogleFonts.dmSans(
                      color: AppColors.bodyText,
                      fontSize: AppTextSizes.small,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
        final action = FilledButton.tonal(
          onPressed: () => Navigator.of(context).pushNamed(feature.actionRoute),
          style: FilledButton.styleFrom(
            backgroundColor: Colors.white,
            foregroundColor: AppColors.primaryStrong,
            minimumSize: compact
                ? const Size.fromHeight(44)
                : const Size(44, 44),
          ),
          child: Text(feature.actionLabel),
        );

        return Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: feature.accentSoft,
            borderRadius: AppRadii.card,
            border: Border.all(color: feature.accent.withValues(alpha: 0.18)),
          ),
          child: compact
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [message, const SizedBox(height: 16), action],
                )
              : Row(
                  children: [
                    Expanded(child: message),
                    const SizedBox(width: 12),
                    action,
                  ],
                ),
        );
      },
    );
  }
}

/// Marks preview figures as illustrative so they are not read as user data.
const _kPreviewExampleLabel = 'EXAMPLE';

class ReportsPreview extends StatelessWidget {
  const ReportsPreview({super.key});

  @override
  Widget build(BuildContext context) {
    const bars = [0.45, 0.72, 0.58, 0.88, 0.68, 1.0];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.assessment_rounded, color: AppColors.primary),
            const SizedBox(width: 9),
            Text(
              'Monthly overview',
              style: textStyle(
                AppTextSizes.label,
                weight: FontWeight.w700,
                color: AppColors.ink,
              ),
            ),
            const Spacer(),
            const _PreviewChip(label: _kPreviewExampleLabel),
          ],
        ),
        const SizedBox(height: 24),
        SizedBox(
          height: 104,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var index = 0; index < bars.length; index++) ...[
                Expanded(
                  child: Container(
                    height: 82 * bars[index],
                    decoration: BoxDecoration(
                      color: index == bars.length - 1
                          ? AppColors.primary
                          : AppColors.primary.withValues(alpha: 0.18),
                      borderRadius: const BorderRadius.vertical(
                        top: AppRadii.compactRadius,
                      ),
                    ),
                  ),
                ),
                if (index < bars.length - 1) const SizedBox(width: 8),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        const Row(
          children: [
            Expanded(
              child: _PreviewMetric(label: 'INCOME', value: '+12.4%'),
            ),
            SizedBox(width: 8),
            Expanded(
              child: _PreviewMetric(label: 'SAVED', value: '₹18.2K'),
            ),
          ],
        ),
      ],
    );
  }
}

class InvestmentsPreview extends StatelessWidget {
  const InvestmentsPreview({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.show_chart_rounded, color: AppColors.success),
            const SizedBox(width: 9),
            Text(
              'Portfolio value',
              style: textStyle(
                AppTextSizes.label,
                weight: FontWeight.w700,
                color: AppColors.ink,
              ),
            ),
            const Spacer(),
            const _PreviewChip(label: _kPreviewExampleLabel),
          ],
        ),
        const SizedBox(height: 20),
        Text(
          '₹4,82,640',
          style: GoogleFonts.dmSans(
            color: AppColors.ink,
            fontSize: AppTextSizes.headlineLarge,
            letterSpacing: -0.8,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 18),
        const SizedBox(height: 68, width: double.infinity, child: _TrendLine()),
        const SizedBox(height: 16),
        const Row(
          children: [
            Expanded(
              child: _Allocation(
                label: 'Equity',
                value: 62,
                color: AppColors.primary,
              ),
            ),
            SizedBox(width: 8),
            Expanded(
              child: _Allocation(
                label: 'Funds',
                value: 38,
                color: AppColors.success,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _PreviewChip extends StatelessWidget {
  final String label;

  const _PreviewChip({required this.label});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
    decoration: BoxDecoration(
      color: AppColors.successSoft,
      borderRadius: AppRadii.compact,
    ),
    child: Text(
      label,
      style: textStyle(
        AppTextSizes.small,
        weight: FontWeight.w700,
        color: AppColors.successInk,
      ),
    ),
  );
}

class _PreviewMetric extends StatelessWidget {
  final String label;
  final String value;

  const _PreviewMetric({required this.label, required this.value});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: AppColors.statBackground,
      borderRadius: AppRadii.control,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: textStyle(
            AppTextSizes.small,
            weight: FontWeight.w600,
            color: AppColors.muted,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: textStyle(
            AppTextSizes.label,
            weight: FontWeight.w700,
            color: AppColors.ink,
          ),
        ),
      ],
    ),
  );
}

class _Allocation extends StatelessWidget {
  final String label;
  final int value;
  final Color color;

  const _Allocation({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: textStyle(AppTextSizes.small, color: AppColors.bodyText),
            ),
          ),
          Text(
            '$value%',
            style: textStyle(
              AppTextSizes.small,
              weight: FontWeight.w700,
              color: AppColors.ink,
            ),
          ),
        ],
      ),
      const SizedBox(height: 6),
      LinearProgressIndicator(
        value: value / 100,
        minHeight: 5,
        borderRadius: AppRadii.pill,
        color: color,
        backgroundColor: color.withValues(alpha: 0.13),
      ),
    ],
  );
}

class _TrendLine extends StatelessWidget {
  const _TrendLine();

  @override
  Widget build(BuildContext context) => CustomPaint(painter: _TrendPainter());
}

class _TrendPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final fill = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [AppColors.successBorder, Color(0x0010B981)],
      ).createShader(Offset.zero & size);
    final stroke = Paint()
      ..color = AppColors.success
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final path = Path()
      ..moveTo(0, size.height * .82)
      ..cubicTo(
        size.width * .18,
        size.height * .7,
        size.width * .2,
        size.height * .86,
        size.width * .36,
        size.height * .5,
      )
      ..cubicTo(
        size.width * .49,
        size.height * .23,
        size.width * .61,
        size.height * .58,
        size.width * .72,
        size.height * .3,
      )
      ..cubicTo(
        size.width * .83,
        size.height * .05,
        size.width * .91,
        size.height * .28,
        size.width,
        0,
      );
    final area = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(area, fill);
    canvas.drawPath(path, stroke);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
