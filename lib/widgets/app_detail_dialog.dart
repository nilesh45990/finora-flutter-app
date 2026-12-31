import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../theme/app_colors.dart';

/// Opens a consistently styled detail dialog used across the app.
Future<T?> showAppDetailDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) {
  return showDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierColor: AppColors.showcaseEnd.withValues(alpha: .62),
    builder: builder,
  );
}

/// Shared shell for rich, read-only detail dialogs.
///
/// Feature-specific content belongs in [summary] and [child], while the modal
/// sizing, surface, heading, close affordance, and scrolling remain consistent.
class AppDetailDialog extends StatelessWidget {
  final String eyebrow;
  final String title;
  final Widget summary;
  final Widget child;
  final double maxWidth;
  final EdgeInsetsGeometry contentPadding;

  const AppDetailDialog({
    super.key,
    required this.eyebrow,
    required this.title,
    required this.summary,
    required this.child,
    this.maxWidth = 580,
    this.contentPadding = const EdgeInsets.fromLTRB(24, 22, 24, 24),
  });

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      elevation: 18,
      shadowColor: AppColors.showcaseEnd.withValues(alpha: .24),
      backgroundColor: Colors.transparent,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: AppRadii.card),
      child: Container(
        constraints: BoxConstraints(
          maxWidth: maxWidth,
          maxHeight: MediaQuery.sizeOf(context).height * .9,
        ),
        color: AppColors.card,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(24, 20, 20, 24),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [AppColors.primarySoft, AppColors.card],
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                eyebrow.toUpperCase(),
                                style: GoogleFonts.dmSans(
                                  fontSize: AppTextSizes.small,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 1.25,
                                  color: AppColors.primary,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                title,
                                style: textStyle(
                                  AppTextSizes.titleLarge,
                                  weight: FontWeight.w600,
                                  color: AppColors.ink,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Close',
                          onPressed: () => Navigator.of(context).pop(),
                          style: IconButton.styleFrom(
                            foregroundColor: AppColors.bodyText,
                            backgroundColor: AppColors.primary.withValues(
                              alpha: .08,
                            ),
                          ),
                          icon: const Icon(Icons.close_rounded, size: 20),
                        ),
                      ],
                    ),
                    const SizedBox(height: 22),
                    summary,
                  ],
                ),
              ),
              Padding(padding: contentPadding, child: child),
            ],
          ),
        ),
      ),
    );
  }
}
