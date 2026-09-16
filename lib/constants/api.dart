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
}
