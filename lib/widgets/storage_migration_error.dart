import 'package:flutter/material.dart';

import '../constants/branding.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';

/// Shown instead of the app while saved data cannot be moved to its new names.
/// Opening the app anyway would make that data look lost.
class StorageMigrationError extends StatelessWidget {
  final VoidCallback onRetry;

  const StorageMigrationError({super.key, required this.onRetry});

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
                  'Could not finish the update',
                  style: ink(AppTextSizes.headline, weight: FontWeight.w700),
                ),
                const SizedBox(height: 12),
                Text(
                  'Your data is still saved on this device. Please do not uninstall the app. Unlock your phone, check that it has free storage, and try again.',
                  style: ink(AppTextSizes.label),
                ),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: onRetry,
                  child: const Text('Try again'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
