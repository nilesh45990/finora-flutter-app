import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import 'auth_api.dart';

/// The Sentry project key. Empty means crash reporting is off.
const String _sentryDsn = String.fromEnvironment('SENTRY_DSN');
const String _environment = 'production';
const String _screenTag = 'screen';
const String _unnamedScreen = 'unnamed';
const Duration _startTimeout = Duration(seconds: 5);
const int _offlineStatus = 0;
const int _unauthorizedStatus = 401;
final RegExp _digits = RegExp(r'\d+');

/// Starts crash reporting in phone release builds that have a key. A reporting
/// problem never stops the app from opening.
Future<void> startCrashReporting() async {
  // In browsers Sentry's own script sends raw errors without our clean-up.
  if (!kReleaseMode || kIsWeb || _sentryDsn.isEmpty) return;
  try {
    await SentryFlutter.init((options) {
      options.dsn = _sentryDsn;
      configureCrashReporting(options);
    }).timeout(_startTimeout);
  } catch (error) {
    debugPrint('Crash reporting did not start: ${error.runtimeType}');
  }
}

/// Turns off everything that could record what the user sees, types or requests.
@visibleForTesting
void configureCrashReporting(SentryFlutterOptions options) {
  options
    ..environment = _environment
    ..sendDefaultPii = false
    ..maxBreadcrumbs = 0
    ..enablePrintBreadcrumbs = false
    ..enableAutoNativeBreadcrumbs = false
    ..enableUserInteractionBreadcrumbs = false
    ..enableUserInteractionTracing = false
    ..recordHttpBreadcrumbs = false
    ..captureFailedRequests = false
    ..enableAutoPerformanceTracing = false
    ..attachScreenshot = false
    ..attachViewHierarchy = false
    ..beforeSend = removePrivateDetails;
}

/// Rebuilds a report from the few fields we allow, so anything added by the app
/// or a later Sentry version stays on the device. Dropped if that fails.
/// Sentry sends attachments separately, so never add any.
@visibleForTesting
SentryEvent? removePrivateDetails(SentryEvent event, Hint hint) {
  try {
    if (_isExpected(event.throwable)) return null;
    final screen = event.tags?[_screenTag];
    final device = event.contexts.device;
    final system = event.contexts.operatingSystem;
    final app = event.contexts.app;
    return SentryEvent(
      eventId: event.eventId,
      timestamp: event.timestamp,
      platform: event.platform,
      level: event.level,
      release: event.release,
      dist: event.dist,
      environment: event.environment,
      sdk: event.sdk,
      debugMeta: event.debugMeta,
      tags: {_screenTag: ?screen},
      exceptions: [
        for (final exception in event.exceptions ?? const <SentryException>[])
          SentryException(
            type: exception.type,
            value: _safeMessage(exception.throwable),
            stackTrace: exception.stackTrace,
            mechanism: exception.mechanism == null
                ? null
                : Mechanism(
                    type: exception.mechanism!.type,
                    handled: exception.mechanism!.handled,
                  ),
          ),
      ],
      contexts: Contexts(
        device: device == null
            ? null
            : SentryDevice(
                manufacturer: device.manufacturer,
                model: device.model,
              ),
        operatingSystem: system == null
            ? null
            : SentryOperatingSystem(name: system.name, version: system.version),
        app: app == null
            ? null
            : SentryApp(version: app.version, build: app.build),
      ),
    );
  } catch (_) {
    return null;
  }
}

// Being offline or signed out is normal, not a crash.
bool _isExpected(Object? error) =>
    error is ApiException &&
    (error.status == _offlineStatus || error.status == _unauthorizedStatus);

/// Error text can quote what the user typed or a server reply, so only messages
/// written by Dart and Flutter are kept, without their numbers.
String? _safeMessage(Object? error) {
  if (error is ApiException) {
    return 'HTTP ${error.status} ${error.code ?? ''}'.trim();
  }
  if (error is TypeError ||
      error is NoSuchMethodError ||
      error is RangeError ||
      error is FlutterError) {
    return '$error'.split('\n').first.replaceAll(_digits, '#');
  }
  return null;
}

/// Adds the current screen's route name to crash reports, never its arguments.
class CrashScreenObserver extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _record(route);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      _record(newRoute);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _record(previousRoute);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _record(previousRoute);

  void _record(Route<dynamic>? route) {
    // Dialogs and sheets belong to the screen below them.
    if (route is! PageRoute || !Sentry.isEnabled) return;
    final screen = route.settings.name ?? _unnamedScreen;
    unawaited(
      Future.value(
        Sentry.configureScope((scope) => scope.setTag(_screenTag, screen)),
      ),
    );
  }
}
