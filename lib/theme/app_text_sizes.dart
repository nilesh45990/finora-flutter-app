/// Shared font-size scale for the whole app.
///
/// Pick the closest step instead of adding one-off sizes. [caption] is the
/// smallest size allowed for readable text.
abstract final class AppTextSizes {
  static const double caption = 12;
  static const double small = 13;
  static const double label = 14;
  static const double body = 15;
  static const double bodyLarge = 16;
  static const double title = 18;
  static const double titleLarge = 20;
  static const double headline = 22;
  static const double headlineLarge = 24;
  static const double display = 28;
  static const double displayLarge = 32;
  static const double hero = 42;

  /// Largest system text-size multiplier the app honours. Fixed-height bars
  /// and pinned filter rows stay readable up to this point.
  static const double maxTextScale = 1.4;

  /// Bottom-bar labels scale less, matching platform tab bars.
  static const double maxTabLabelTextScale = 1.15;
}
