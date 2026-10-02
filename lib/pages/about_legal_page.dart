import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../constants/branding.dart';
import '../theme/app_colors.dart';
import '../widgets/app_shell.dart';
import '../widgets/dashboard_widgets.dart';

class AboutLegalPage extends StatelessWidget {
  const AboutLegalPage({super.key});

  @override
  Widget build(BuildContext context) {
    return AppShell(
      title: 'About & Legal',
      sub: 'Learn about ${Branding.productName} and review our policies',
      selectedId: 'about',
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          FinCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 52,
                  height: 52,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius: AppRadii.card,
                    gradient: const LinearGradient(
                      colors: [AppColors.primary, AppColors.logoGradientEnd],
                    ),
                  ),
                  child: Text(
                    'F',
                    style: GoogleFonts.dmSans(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  Branding.productName,
                  style: ink(22, weight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                Text(
                  'Feel at home with your money.',
                  style: ink(16, weight: FontWeight.w700),
                ),
                const SizedBox(height: 10),
                Text(
                  '${Branding.productName} brings your spending, budgets, bills, debts, and goals into one calm place. It helps you understand what changed and decide what to do next without wrestling with a spreadsheet.',
                  style: GoogleFonts.dmSans(
                    fontSize: 13,
                    height: 1.6,
                    color: AppColors.bodyText,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _LinkCard(
            icon: Icons.privacy_tip_outlined,
            title: 'Privacy Policy',
            description: 'How we collect, use, share, and protect your data.',
            onTap: () => Navigator.of(context).pushNamed('/privacy'),
          ),
          const SizedBox(height: 12),
          _LinkCard(
            icon: Icons.description_outlined,
            title: 'Terms of Service',
            description: 'The terms that apply when you use the service.',
            onTap: () => Navigator.of(context).pushNamed('/terms'),
          ),
          const SizedBox(height: 16),
          FinCard(
            showShadow: false,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.verified_user_outlined,
                  color: AppColors.success,
                  size: 22,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Your financial information powers your experience—not advertising. AI and imported transaction results stay as drafts until you review and confirm them.',
                    style: muted(12),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LinkCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String description;
  final VoidCallback onTap;

  const _LinkCard({
    required this.icon,
    required this.title,
    required this.description,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.card,
      borderRadius: AppRadii.card,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadii.card,
        child: Ink(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            border: Border.all(color: AppColors.cardBorder),
            borderRadius: AppRadii.card,
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppColors.primarySoft,
                  borderRadius: AppRadii.control,
                ),
                child: Icon(icon, color: AppColors.primary, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: ink(14, weight: FontWeight.w700)),
                    const SizedBox(height: 3),
                    Text(description, style: muted(12)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: AppColors.muted),
            ],
          ),
        ),
      ),
    );
  }
}
