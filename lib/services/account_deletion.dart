import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/api.dart';
import '../offline/offline_store.dart';
import '../constants/features.dart';
import '../state/period.dart';
import 'app_lock_service.dart';
import 'auth_api.dart';
import 'message_sync_api.dart';
import 'payments_api.dart';

const String _appleSubscriptionsUrl =
    'https://apps.apple.com/account/subscriptions';
const String _googleSubscriptionsUrl =
    'https://play.google.com/store/account/subscriptions';

/// Store page where this device's user cancels a subscription, or null when
/// the platform has no app store.
String? storeSubscriptionsUrl() => switch (paymentClientType()) {
  paymentClientIos => _appleSubscriptionsUrl,
  paymentClientAndroid => _googleSubscriptionsUrl,
  _ => null,
};

/// Permanently deletes the signed-in account, then removes its data from this
/// device. Throws without touching local data when the server refuses.
Future<void> deleteAccount(String password) async {
  await apiDelete(
    '${ApiConfig.apiBase}/api/v1/users/me',
    jsonBody: {
      'current_password': derivePasswordSha256(
        password,
        ApiConfig.authSaltBase64,
      ),
    },
    // The server may cancel web billing before it deletes a large history.
    timeout: slowRequestTimeout,
  );
  await _clearDeviceData();
}

Future<void> _clearDeviceData() async {
  final owner = offlineStore.owner;
  if (owner != null) await offlineStore.purge(owner);
  final steps = <Future<void> Function()>[
    if (smsImportFeatureEnabled &&
        defaultTargetPlatform == TargetPlatform.android &&
        !kIsWeb)
      () => setAutomaticMessageSyncEnabled(false),
    clearAuth,
    AppLockService.disable,
    () async {
      final preferences = await SharedPreferences.getInstance();
      await preferences.clear();
    },
    // Reload after clearing so the next user starts from the default period.
    periodStore.load,
  ];
  for (final step in steps) {
    try {
      await step();
    } catch (error) {
      // The account is already gone, so one failed step must not stop the rest
      // or be reported to the user as a failed deletion.
      debugPrint('Account deletion cleanup step failed: ${error.runtimeType}');
    }
  }
  clearPremiumAccess();
}
