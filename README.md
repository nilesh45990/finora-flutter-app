# finora_app

A new Flutter project.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Learn Flutter](https://docs.flutter.dev/get-started/learn-flutter)
- [Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Flutter learning resources](https://docs.flutter.dev/reference/learning-resources)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.

## Release builds

A release build needs both settings below. Without them the app shows a
"cannot start" screen that names the missing setting. `AUTH_SALT` must be the
same value as `VITE_AUTH_SALT` on the website, or existing users cannot log in.

```bash
flutter build appbundle --release \
  --dart-define=API_BASE=https://your-server.example \
  --dart-define=AUTH_SALT=your-base64-salt \
  --dart-define=SUPPORT_EMAIL=support@your-domain.example \
  --dart-define=SENTRY_DSN=https://your-key@your-org.ingest.sentry.io/your-project
```

`SENTRY_DSN` turns on crash reporting. It works only in release builds, and
leaving it out turns reporting off. In the Sentry project's security and privacy
settings, also turn on the option that prevents storing IP addresses.

Use the same `--dart-define` values with `flutter build ipa --release` for iOS.
