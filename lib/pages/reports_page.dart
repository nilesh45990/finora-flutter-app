import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import 'feature_coming_soon_page.dart';

class ReportsPage extends StatelessWidget {
  const ReportsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const FeatureComingSoonPage(
      feature: ComingSoonFeature(
        title: 'Reports',
        subtitle: 'A clearer view of where your money goes',
        selectedId: 'reports',
        eyebrow: 'In the works',
        headline: 'Your finances, beautifully explained.',
        description: 'Turn everyday transactions into clear, shareable stories about your income, spending, and progress.',
        icon: Icons.assessment_outlined,
        accent: Color(0xFFA78BFA),
        accentSoft: AppColors.primarySoft,
        preview: ReportsPreview(),
        actionLabel: 'View insights',
        actionRoute: '/insights',
        capabilities: [
          ComingSoonCapability(
            icon: Icons.auto_graph_rounded,
            title: 'Smart summaries',
            description: 'See trends and changes without digging through rows of transactions.',
          ),
          ComingSoonCapability(
            icon: Icons.tune_rounded,
            title: 'Flexible breakdowns',
            description: 'Compare categories, accounts, and custom time periods in a few taps.',
          ),
          ComingSoonCapability(
            icon: Icons.ios_share_rounded,
            title: 'Easy exports',
            description: 'Create clean reports ready to save, share, or use at tax time.',
          ),
        ],
      ),
    );
  }
}
