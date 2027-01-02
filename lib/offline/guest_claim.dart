import 'package:flutter/material.dart';

import '../constants/api.dart';
import '../services/auth_api.dart';
import '../services/session_store.dart';
import 'offline_store.dart';
import 'offline_sync.dart';

enum GuestClaimChoice { merge, discard }

/// Copies or discards guest data after a successful cloud sign-in.
Future<void> claimGuestDataAfterSignIn(BuildContext context) async {
  final guestUserId = await getGuestUserId();
  if (guestUserId == null) {
    await startOfflineSession();
    return;
  }

  Json? guestLedger;
  var guestHasData = false;
  try {
    await offlineStore.open(guestUserId, provision: true);
    await offlineStore.initializeGuestVault();
    guestHasData = await offlineStore.hasUserCreatedData();
    if (guestHasData) guestLedger = await offlineStore.exportLedger();
  } catch (error) {
    await _keepGuestData('Could not read guest data', error);
    return;
  }

  await startOfflineSession(sync: false);
  if (!guestHasData || guestLedger == null) {
    await _finishClaim(guestUserId);
    return;
  }

  var cloudHasData = false;
  try {
    final response = await apiGet(
      '${ApiConfig.apiBase}/api/v1/offline-sync/snapshot',
    );
    final data = response is Map ? response['data'] : null;
    if (data is Map) {
      cloudHasData =
          _hasRows(data['accounts']) || _hasRows(data['transactions']);
    }
  } catch (_) {
    // A new or unreachable account can still receive the local guest ledger.
  }

  var choice = GuestClaimChoice.merge;
  if (cloudHasData && context.mounted) {
    choice =
        await showDialog<GuestClaimChoice>(
          context: context,
          barrierDismissible: false,
          builder: (dialogContext) => AlertDialog(
            title: const Text('This account already has cloud data'),
            content: const Text(
              'Choose whether to merge the records saved on this device or replace them with the cloud backup.',
            ),
            actions: [
              TextButton(
                onPressed: () =>
                    Navigator.pop(dialogContext, GuestClaimChoice.discard),
                child: const Text('Discard local data & download cloud backup'),
              ),
              FilledButton(
                onPressed: () =>
                    Navigator.pop(dialogContext, GuestClaimChoice.merge),
                child: const Text('Merge local data with my account'),
              ),
            ],
          ),
        ) ??
        GuestClaimChoice.merge;
  }

  if (choice == GuestClaimChoice.merge) {
    try {
      final owner = offlineStore.owner;
      if (owner == null || isGuestOwner(owner)) {
        throw StateError('The account database is not open.');
      }
      if (!await offlineStore.initialized) {
        await syncOfflineData();
      }
      if (!await offlineStore.initialized) {
        await offlineStore.initializeGuestVault();
      }
      await offlineStore.importClaimedRecords(guestLedger);
    } catch (error) {
      await _keepGuestData('Could not merge guest data', error);
      return;
    }
  }

  await _finishClaim(guestUserId);
}

/// Leaves the guest vault and its ID in place, so the next sign-in can retry.
Future<void> _keepGuestData(String problem, Object error) async {
  await startOfflineSession();
  offlineSyncStatus.value =
      '$problem. It is still saved on this device: $error';
}

Future<void> _finishClaim(String guestUserId) async {
  await offlineStore.purge(guestUserId);
  await clearGuestUserId();
  await startOfflineSession();
}

bool _hasRows(dynamic value) => value is List && value.isNotEmpty;
