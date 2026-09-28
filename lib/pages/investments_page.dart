import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import 'feature_coming_soon_page.dart';

class InvestmentsPage extends StatelessWidget {
  const InvestmentsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const FeatureComingSoonPage(
      feature: ComingSoonFeature(
        title: 'Investments',
        subtitle: 'Your portfolio and long-term growth in one place',
        selectedId: 'investments',
        eyebrow: 'Coming soon',
        headline: 'See your wealth grow with clarity.',
        description: 'Bring your investments together, understand allocation, and follow long-term performance alongside the rest of your finances.',
        icon: Icons.trending_up_rounded,
        accent: Color(0xFF6EE7B7),
        accentSoft: AppColors.successSoft,
        preview: InvestmentsPreview(),
        actionLabel: 'Review goals',
        actionRoute: '/goals',
        capabilities: [
          ComingSoonCapability(
            icon: Icons.account_balance_rounded,
            title: 'One portfolio view',
            description: 'Track holdings across accounts without losing sight of the big picture.',
          ),
          ComingSoonCapability(
            icon: Icons.donut_large_rounded,
            title: 'Allocation insights',
            description: 'Understand how your money is distributed across asset classes.',
          ),
          ComingSoonCapability(
            icon: Icons.timeline_rounded,
            title: 'Performance tracking',
            description: 'Follow returns and progress toward the goals that matter to you.',
          ),
        ],
      ),
    );
  }
}
