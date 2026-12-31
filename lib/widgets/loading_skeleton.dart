import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// Placeholder layout shown while a page's first data load is in flight.
///
/// Blocks pulse gently (static when the platform asks for reduced motion) and
/// the whole skeleton is announced once as [semanticLabel].
class LoadingSkeleton extends StatefulWidget {
  static const Duration _pulseDuration = Duration(milliseconds: 900);
  static const double _minOpacity = .45;

  final List<Widget> children;
  final String semanticLabel;
  final EdgeInsetsGeometry padding;

  const LoadingSkeleton({
    super.key,
    required this.children,
    this.semanticLabel = 'Loading…',
    this.padding = EdgeInsets.zero,
  });

  /// Balance card followed by summary and section cards.
  factory LoadingSkeleton.dashboard({Key? key}) => LoadingSkeleton(
    key: key,
    semanticLabel: 'Loading dashboard…',
    children: const [
      SkeletonBlock(height: 180),
      _gap,
      SkeletonCard(lines: 3),
      _gap,
      SkeletonCard(lines: 4),
    ],
  );

  /// Summary card, search bar and a list of transaction rows.
  factory LoadingSkeleton.transactions({Key? key}) => LoadingSkeleton(
    key: key,
    semanticLabel: 'Loading transactions…',
    children: [
      const SkeletonBlock(height: 110),
      _gap,
      const SkeletonBlock(height: 44),
      _gap,
      for (var i = 0; i < 6; i++) ...[const SkeletonListRow(), _smallGap],
    ],
  );

  /// Score card followed by insight cards.
  factory LoadingSkeleton.insights({Key? key}) => LoadingSkeleton(
    key: key,
    semanticLabel: 'Preparing your coaching view…',
    children: const [
      SkeletonBlock(height: 160),
      _gap,
      SkeletonCard(lines: 3),
      _gap,
      SkeletonCard(lines: 3),
      _gap,
      SkeletonCard(lines: 2),
    ],
  );

  static const Widget _gap = SizedBox(height: 14);
  static const Widget _smallGap = SizedBox(height: 8);

  @override
  State<LoadingSkeleton> createState() => _LoadingSkeletonState();
}

class _LoadingSkeletonState extends State<LoadingSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: LoadingSkeleton._pulseDuration,
    lowerBound: LoadingSkeleton._minOpacity,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: widget.semanticLabel,
    liveRegion: true,
    child: ExcludeSemantics(
      child: FadeTransition(
        opacity: _controller,
        child: SingleChildScrollView(
          physics: const NeverScrollableScrollPhysics(),
          padding: widget.padding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: widget.children,
          ),
        ),
      ),
    ),
  );
}

/// A single grey placeholder shape.
class SkeletonBlock extends StatelessWidget {
  final double height;
  final double? width;
  final BorderRadius borderRadius;

  const SkeletonBlock({
    super.key,
    required this.height,
    this.width,
    this.borderRadius = AppRadii.card,
  });

  @override
  Widget build(BuildContext context) => Container(
    height: height,
    width: width,
    decoration: BoxDecoration(
      color: AppColors.trackBackground,
      borderRadius: borderRadius,
    ),
  );
}

/// White card with a title bar and [lines] text bars.
class SkeletonCard extends StatelessWidget {
  static const double _lineHeight = 12;

  final int lines;

  const SkeletonCard({super.key, this.lines = 3});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: AppColors.card,
      borderRadius: AppRadii.card,
      border: Border.all(color: AppColors.cardBorder),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SkeletonBlock(
          height: 16,
          width: 140,
          borderRadius: AppRadii.compact,
        ),
        for (var i = 0; i < lines; i++) ...[
          const SizedBox(height: 12),
          FractionallySizedBox(
            widthFactor: i == lines - 1 ? .6 : 1,
            child: const SkeletonBlock(
              height: _lineHeight,
              borderRadius: AppRadii.compact,
            ),
          ),
        ],
      ],
    ),
  );
}

/// Icon, two text bars and an amount, shaped like a transaction row.
class SkeletonListRow extends StatelessWidget {
  const SkeletonListRow({super.key});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: AppColors.card,
      borderRadius: AppRadii.card,
      border: Border.all(color: AppColors.cardBorder),
    ),
    child: const Row(
      children: [
        SkeletonBlock(height: 40, width: 40, borderRadius: AppRadii.control),
        SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SkeletonBlock(height: 13, borderRadius: AppRadii.compact),
              SizedBox(height: 8),
              SkeletonBlock(
                height: 11,
                width: 120,
                borderRadius: AppRadii.compact,
              ),
            ],
          ),
        ),
        SizedBox(width: 16),
        SkeletonBlock(height: 14, width: 64, borderRadius: AppRadii.compact),
      ],
    ),
  );
}
