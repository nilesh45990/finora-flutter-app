import 'package:flutter/material.dart';

import '../constants/branding.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';

/// Replaces the whole app when a release was built without its required settings.
class BuildConfigurationError extends StatelessWidget {
  final List<String> problems;

  const BuildConfigurationError({super.key, required this.problems});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: Branding.productName,
    debugShowCheckedModeBanner: false,
    theme: AppTheme.light(),
    home: Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${Branding.productName} cannot start',
                  style: ink(AppTextSizes.headline, weight: FontWeight.w700),
                ),
                const SizedBox(height: 12),
                Text(
                  'This version was built without the right settings. Please install the latest version from your app store.',
                  style: ink(AppTextSizes.label),
                ),
                const SizedBox(height: 16),
                for (final problem in problems)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(problem, style: muted(AppTextSizes.small)),
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
