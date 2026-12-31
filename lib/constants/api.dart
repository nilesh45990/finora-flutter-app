import 'dart:convert';

// Mirrors finora-web/src/constants/api.ts + VITE_* env used by Login.tsx.
class ApiConfig {
  ApiConfig._();

  /// Override with: flutter run --dart-define=API_BASE=https://finora-server.vercel.app
  static const String apiBase = String.fromEnvironment(
    'API_BASE',
    defaultValue: 'http://localhost:8081',
  );

  /// Base64 auth salt. Mirrors VITE_AUTH_SALT in web.
  static const String authSaltBase64 = String.fromEnvironment(
    'AUTH_SALT',
    defaultValue: '',
  );

  /// Mirrors VITE_SUPPORT_EMAIL in web. Empty means "no support link".
  static const String supportEmail = String.fromEnvironment(
    'SUPPORT_EMAIL',
    defaultValue: '',
  );

  /// Lists the build settings that are missing or unsafe for a store release.
  /// Messages name the setting but never its value.
  static List<String> releaseProblems() {
    final api = Uri.tryParse(apiBase);
    return [
      if (api == null ||
          api.scheme != 'https' ||
          api.host.isEmpty ||
          api.host == 'localhost')
        'API_BASE must be the https:// address of the server.',
      // The website may run without a salt, so only a malformed one is wrong.
      if (authSaltBase64.isNotEmpty && !_isBase64(authSaltBase64))
        'AUTH_SALT must be the same value as VITE_AUTH_SALT on the website.',
    ];
  }

  static bool _isBase64(String value) {
    try {
      return base64.decode(value.trim()).isNotEmpty;
    } on FormatException {
      return false;
    }
  }
}
