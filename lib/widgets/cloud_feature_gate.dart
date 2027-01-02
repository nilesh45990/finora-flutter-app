import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../constants/branding.dart';
import '../theme/app_colors.dart';

/// Explains that a cloud-only feature needs an account or a connection.
class CloudFeatureGate extends StatelessWidget {
  final String title;
  final String message;
  final bool guest;

  const CloudFeatureGate({
    super.key,
    required this.title,
    required this.message,
    required this.guest,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.cloud_off_outlined,
                size: 40,
                color: AppColors.primary,
              ),
              const SizedBox(height: 16),
              Text(
                title,
                textAlign: TextAlign.center,
                style: GoogleFonts.dmSans(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                message,
                textAlign: TextAlign.center,
                style: GoogleFonts.dmSans(
                  fontSize: 14,
                  height: 1.5,
                  color: AppColors.muted,
                ),
              ),
              if (guest) ...[
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: () => Navigator.of(context).pushNamed('/login'),
                  child: Text('Sign in to ${Branding.productName}'),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).pushNamed('/signup'),
                  child: const Text('Create an account'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
