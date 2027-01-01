# finora_app

- [Offline-first ownership and feature inventory](docs/offline-first-ownership.md)
- [Offline setup and verification](docs/offline-first-implementation.md)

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

A release build needs `API_BASE`. Without it the app shows a "cannot start"
screen that names the setting. `AUTH_SALT` must be exactly the same as
`VITE_AUTH_SALT` on the live website, or existing users cannot log in. The live
website has no salt, so leave `AUTH_SALT` out unless that changes.

```bash
flutter build appbundle --release \
  --dart-define=API_BASE=https://your-server.example \
  --dart-define=SUPPORT_EMAIL=support@your-domain.example \
  --dart-define=SENTRY_DSN=https://your-key@your-org.ingest.sentry.io/your-project
```

`SENTRY_DSN` turns on crash reporting. It works only in release builds, and
leaving it out turns reporting off. In the Sentry project's security and privacy
settings, also turn on the option that prevents storing IP addresses.

Use the same `--dart-define` values with `flutter build ipa --release` for iOS.
