import 'package:flutter/services.dart';

/// Named haptic cues so every screen gives the same feedback for the same
/// kind of outcome.
abstract final class AppHaptics {
  /// A record was saved or created.
  static Future<void> success() => HapticFeedback.lightImpact();

  /// A record was deleted.
  static Future<void> destructive() => HapticFeedback.mediumImpact();

  /// A swipe or toggle crossed its threshold.
  static Future<void> selection() => HapticFeedback.selectionClick();
}
