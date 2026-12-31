import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/billing_client_wrappers.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';
import 'package:in_app_purchase_storekit/in_app_purchase_storekit.dart';
import 'package:in_app_purchase_storekit/store_kit_2_wrappers.dart';

import '../constants/branding.dart';
import 'auth_api.dart';
import 'payments_api.dart';

const String storeApple = 'apple';
const String storeGoogle = 'google';

// StoreKit refuses a new purchase while an earlier one is unfinished.
const String _unfinishedPurchaseCode = 'storekit_duplicate_product_object';
const Duration _restoreResultTimeout = Duration(seconds: 5);
const Set<String> _otherAccountCodes = {
  'STORE_ACCOUNT_MISMATCH',
  'STORE_PURCHASE_ALREADY_LINKED',
};
const Set<int> _temporaryClientErrors = {401, 408, 429};

const String _otherAccountMessage =
    'This purchase belongs to another ${Branding.productName} account. Sign in to that account to use Premium.';
const String _notActiveMessage =
    'Your purchase was verified, but Premium is not active on this account. Contact support and we will help.';
const String _missingPurchaseMessage =
    'The app store did not send the purchase details. If you paid, use Restore purchases instead of paying again.';
const String _switchPurchaseMissingMessage =
    'We could not find your current subscription in Google Play on this device. Use the Google account you subscribed with and try again.';
const String _retryLaterMessage =
    'We could not confirm your purchase yet. Do not pay again. We will try again when you reopen the app.';

/// The app store of this device, or null where purchases are not supported.
String? deviceStoreName() => switch (paymentClientType()) {
  paymentClientIos => storeApple,
  paymentClientAndroid => storeGoogle,
  _ => null,
};

/// A purchase or restore result for the user to read.
class StorePurchaseNotice {
  final String message;
  final bool success;
  final bool offerSupport;

  const StorePurchaseNotice.success(this.message)
    : success = true,
      offerSupport = false;

  const StorePurchaseNotice.problem(this.message, {this.offerSupport = false})
    : success = false;
}

enum _Delivery { active, inactive, otherAccount, retryLater, rejected, skipped }

final StorePurchases storePurchases = StorePurchases._();

/// The app's only app-store purchase listener. It runs while a user is signed
/// in, so a purchase finished after a crash, a delayed approval or outside the
/// Premium page still reaches the server.
class StorePurchases extends ChangeNotifier {
  StorePurchases._();

  StreamSubscription<List<PurchaseDetails>>? _updates;
  AppLifecycleListener? _lifecycle;
  Future<void> _queue = Future.value();
  Completer<List<PurchaseDetails>>? _restoredPurchases;
  // Purchases that need no further attempt during this session.
  final Set<String> _settled = {};
  StorePurchaseNotice? _notice;
  // Changes on every sign-in and sign-out, so late results are never applied
  // to a different user.
  int _session = 0;
  bool _paying = false;
  bool _switchingPlan = false;
  bool _restoring = false;
  int? _recoveringSession;

  bool get paying => _paying;
  bool get restoring => _restoring;

  InAppPurchase get _store => InAppPurchase.instance;

  /// Starts now if a user is signed in, then follows every sign-in and sign-out.
  void followSession() {
    if (deviceStoreName() == null) return;
    signedIn.addListener(_syncWithSession);
    _syncWithSession();
  }

  void _syncWithSession() => signedIn.value ? _start() : _stop();

  void _start() {
    if (_updates != null) return;
    _session++;
    _updates = _store.purchaseStream.listen(
      _onUpdates,
      onError: (Object _) => _finishPaying(
        const StorePurchaseNotice.problem(
          'The app store purchase could not be completed.',
        ),
      ),
    );
    _lifecycle = AppLifecycleListener(onResume: recoverUnfinished);
    unawaited(recoverUnfinished());
  }

  void _stop() {
    _session++;
    unawaited(_updates?.cancel());
    _updates = null;
    _lifecycle?.dispose();
    _lifecycle = null;
    _settled.clear();
    _restoredPurchases = null;
    _notice = null;
    _paying = false;
    _switchingPlan = false;
    _restoring = false;
    // The next user must not inherit this user's Premium state.
    clearPremiumAccess();
    notifyListeners();
  }

  /// Returns the latest result once, so it is not shown again later.
  StorePurchaseNotice? takeNotice() {
    final notice = _notice;
    _notice = null;
    return notice;
  }

  /// Opens the store checkout. Pass [replacesPurchaseToken] to switch an active
  /// Google Play subscription instead of starting a second one.
  Future<void> buy(
    ProductDetails product,
    String billingInterval, {
    String? replacesPurchaseToken,
  }) async {
    final store = deviceStoreName();
    if (_paying || store == null || _updates == null) return;
    final session = _session;
    _paying = true;
    _switchingPlan = replacesPurchaseToken != null;
    notifyListeners();
    try {
      GooglePlayPurchaseDetails? replacedPurchase;
      if (replacesPurchaseToken != null) {
        replacedPurchase = await _googlePurchase(replacesPurchaseToken);
        if (session != _session) return;
        // Without the old purchase, Google Play would bill both plans.
        if (replacedPurchase == null) {
          _finishPaying(
            const StorePurchaseNotice.problem(_switchPurchaseMissingMessage),
          );
          return;
        }
      }
      // Confirm this product is mapped on the server before the store sheet opens.
      final accountToken = await startStoreCheckout(
        store: store,
        productId: product.id,
        billingInterval: billingInterval,
        replacesPurchaseToken: replacesPurchaseToken,
      );
      if (session != _session) return;
      final started = await _store.buyNonConsumable(
        purchaseParam: product is GooglePlayProductDetails
            ? GooglePlayPurchaseParam(
                productDetails: product,
                applicationUserName: accountToken,
                offerToken: product.offerToken,
                // Charge the new plan now and add the unused time to it.
                changeSubscriptionParam: replacedPurchase == null
                    ? null
                    : ChangeSubscriptionParam(
                        oldPurchaseDetails: replacedPurchase,
                        replacementMode: ReplacementMode.chargeFullPrice,
                      ),
              )
            : PurchaseParam(
                productDetails: product,
                applicationUserName: accountToken,
              ),
      );
      if (!started) throw StateError('The app store did not start checkout');
    } catch (error) {
      if (session != _session) return;
      _finishPaying(
        StorePurchaseNotice.problem(
          error is ApiException
              ? error.message
              : error is PlatformException &&
                    error.code == _unfinishedPurchaseCode
              ? 'An earlier purchase is still being confirmed. Use Restore purchases instead of paying again.'
              : 'The app store could not start the purchase. Please try again.',
        ),
      );
    }
  }

  Future<GooglePlayPurchaseDetails?> _googlePurchase(
    String purchaseToken,
  ) async {
    final response = await _store
        .getPlatformAddition<InAppPurchaseAndroidPlatformAddition>()
        .queryPastPurchases();
    for (final purchase in response.pastPurchases) {
      if (purchase.verificationData.serverVerificationData == purchaseToken) {
        return purchase;
      }
    }
    if (response.error != null) {
      throw StateError('Google Play purchases could not be loaded');
    }
    return null;
  }

  Future<void> restore() async {
    if (_restoring || _updates == null) return;
    final session = _session;
    _restoring = true;
    notifyListeners();
    StorePurchaseNotice notice;
    try {
      final restored = Completer<List<PurchaseDetails>>();
      _restoredPurchases = restored;
      await _store.restorePurchases();
      // The store sends the list separately and may send nothing at all.
      final purchases = await restored.future.timeout(
        _restoreResultTimeout,
        onTimeout: () => const [],
      );
      final results = <_Delivery>{};
      await _enqueue(() async {
        for (final purchase in purchases) {
          results.add(await _deliver(purchase, session, requested: true));
        }
      });
      notice = _restoreNotice(results);
    } catch (_) {
      notice = const StorePurchaseNotice.problem(
        'Could not restore purchases. Please try again.',
      );
    }
    if (session != _session) return;
    _restoredPurchases = null;
    _restoring = false;
    _notice = notice;
    notifyListeners();
  }

  StorePurchaseNotice _restoreNotice(Set<_Delivery> results) {
    if (results.contains(_Delivery.active)) {
      return const StorePurchaseNotice.success(
        'Your Premium subscription was restored.',
      );
    }
    if (results.contains(_Delivery.retryLater)) {
      return const StorePurchaseNotice.problem(
        'We found a purchase but could not confirm it. Please try again.',
      );
    }
    if (results.contains(_Delivery.otherAccount)) {
      return const StorePurchaseNotice.problem(_otherAccountMessage);
    }
    if (results.contains(_Delivery.inactive) ||
        results.contains(_Delivery.rejected)) {
      return const StorePurchaseNotice.problem(
        'We found a purchase, but it does not give Premium on this account. Contact support and we will help.',
        offerSupport: true,
      );
    }
    return const StorePurchaseNotice.problem(
      'No active subscription was found for this app store account.',
    );
  }

  /// Finishes paid purchases that an earlier run could not verify.
  Future<void> recoverUnfinished() async {
    if (_recoveringSession == _session || _updates == null) return;
    final session = _session;
    _recoveringSession = session;
    try {
      final purchases = await _unfinishedPurchases();
      if (session == _session) _handleAll(purchases, session, recovered: true);
    } catch (error) {
      // The store may be unavailable; the next start or resume tries again.
      debugPrint('Purchase recovery skipped: ${error.runtimeType}');
    } finally {
      if (_recoveringSession == session) _recoveringSession = null;
    }
  }

  Future<List<PurchaseDetails>> _unfinishedPurchases() async {
    if (deviceStoreName() == storeGoogle) {
      final response = await _store
          .getPlatformAddition<InAppPurchaseAndroidPlatformAddition>()
          .queryPastPurchases();
      return response.pastPurchases
          .where(
            (purchase) =>
                purchase.status == PurchaseStatus.purchased &&
                purchase.pendingCompletePurchase,
          )
          .toList();
    }
    final transactions = await SK2Transaction.unfinishedTransactions();
    return [
      for (final transaction in transactions)
        SK2PurchaseDetails(
          productID: transaction.productId,
          purchaseID: transaction.id,
          verificationData: PurchaseVerificationData(
            localVerificationData: transaction.jsonRepresentation ?? '',
            serverVerificationData: transaction.receiptData ?? '',
            source: storeApple,
          ),
          transactionDate: transaction.purchaseDate,
          status: PurchaseStatus.purchased,
          appAccountToken: transaction.appAccountToken,
        ),
    ];
  }

  void _onUpdates(List<PurchaseDetails> purchases) {
    final restored = _restoredPurchases;
    if (restored != null &&
        !restored.isCompleted &&
        purchases.every((item) => item.status == PurchaseStatus.restored)) {
      restored.complete(purchases);
      return;
    }
    _handleAll(purchases, _session);
  }

  void _handleAll(
    List<PurchaseDetails> purchases,
    int session, {
    bool recovered = false,
  }) {
    unawaited(
      _enqueue(() async {
        for (final purchase in purchases) {
          await _handleUpdate(purchase, session, recovered: recovered);
        }
      }),
    );
  }

  // One at a time: the store can report the same purchase more than once.
  Future<void> _enqueue(Future<void> Function() task) =>
      _queue = _queue.then((_) => task()).catchError((Object error) {
        debugPrint('Purchase update failed: ${error.runtimeType}');
      });

  Future<void> _handleUpdate(
    PurchaseDetails purchase,
    int session, {
    required bool recovered,
  }) async {
    if (session != _session) return;
    switch (purchase.status) {
      case PurchaseStatus.pending:
        _finishPaying(
          StorePurchaseNotice.success(
            _switchingPlan
                ? 'Your payment is waiting for approval. Your current plan continues until Google Play confirms the switch.'
                : 'Your payment is waiting for approval. Premium starts once the app store confirms it.',
          ),
        );
      case PurchaseStatus.canceled:
        _finishPaying(null);
      case PurchaseStatus.error:
        _finishPaying(
          const StorePurchaseNotice.problem(
            'The app store did not complete this purchase. If you already have a subscription, use Restore purchases.',
          ),
        );
      case PurchaseStatus.purchased when purchase.productID.isEmpty:
        // Google Play can report success without a purchase. There is nothing to
        // verify, so release the buy button and look for the real one.
        if (_paying) {
          _finishPaying(
            const StorePurchaseNotice.problem(_missingPurchaseMessage),
          );
        }
        unawaited(recoverUnfinished());
      case PurchaseStatus.purchased:
      case PurchaseStatus.restored:
        // An older unfinished purchase is not the one being bought right now.
        final requested = _paying && !recovered;
        final wasActive = premiumAccess.value?.active == true;
        final result = await _deliver(purchase, session, requested: requested);
        if (session != _session || result == _Delivery.skipped) return;
        // Renewals and retries stay silent unless they turn Premium on.
        if (requested || (result == _Delivery.active && !wasActive)) {
          _finishPaying(_purchaseNotice(result));
        } else {
          notifyListeners();
        }
    }
  }

  StorePurchaseNotice _purchaseNotice(_Delivery result) => switch (result) {
    _Delivery.active => StorePurchaseNotice.success(
      _switchingPlan
          ? 'You are now on the yearly plan.'
          : 'Purchase verified. Premium is now active.',
    ),
    _Delivery.otherAccount => const StorePurchaseNotice.problem(
      _otherAccountMessage,
    ),
    _Delivery.retryLater => const StorePurchaseNotice.problem(
      _retryLaterMessage,
    ),
    _Delivery.rejected => const StorePurchaseNotice.problem(
      'The app store purchase could not be verified. Contact support and we will help.',
      offerSupport: true,
    ),
    _Delivery.inactive || _Delivery.skipped =>
      const StorePurchaseNotice.problem(_notActiveMessage, offerSupport: true),
  };

  /// Verifies one purchase on the server, and only then tells the store it was
  /// delivered. An unverified purchase stays open so it is retried.
  Future<_Delivery> _deliver(
    PurchaseDetails purchase,
    int session, {
    required bool requested,
  }) async {
    final store = deviceStoreName();
    final receipt = purchase.verificationData.serverVerificationData;
    if (store == null || purchase.productID.isEmpty || receipt.isEmpty) {
      return _Delivery.skipped;
    }
    final key = purchase.purchaseID ?? receipt;
    if (!requested && _settled.contains(key)) return _Delivery.skipped;

    final owner = _purchaseAccountToken(purchase);
    // Without an owner, only link a purchase the user is asking for right now.
    if (owner == null && !requested) return _Delivery.skipped;

    final AccessSnapshot access;
    try {
      final current =
          await getCachedPremiumAccess() ?? await getAccessSnapshot();
      if (session != _session) return _Delivery.skipped;
      if (owner != null && owner != current.storeAccountToken.toLowerCase()) {
        _settled.add(key);
        return _Delivery.otherAccount;
      }
      access = await verifyStorePurchase(
        store: store,
        productId: purchase.productID,
        purchaseId: purchase.purchaseID,
        verificationData: receipt,
      );
    } catch (error) {
      if (session != _session) return _Delivery.skipped;
      if (error is! ApiException || _isTemporary(error)) {
        return _Delivery.retryLater;
      }
      _settled.add(key);
      return _otherAccountCodes.contains(error.code)
          ? _Delivery.otherAccount
          : _Delivery.rejected;
    }

    try {
      // StoreKit keeps a restored purchase open too if it was never finished.
      if (purchase.pendingCompletePurchase || purchase is SK2PurchaseDetails) {
        await _store.completePurchase(purchase);
      }
      if (session == _session) _settled.add(key);
    } catch (error) {
      // Premium is already saved on the server; the next recovery finishes this.
      debugPrint('Purchase completion delayed: ${error.runtimeType}');
    }
    if (session != _session) {
      // The user signed out while this was running.
      clearPremiumAccess();
      return _Delivery.skipped;
    }
    return access.active ? _Delivery.active : _Delivery.inactive;
  }

  bool _isTemporary(ApiException error) =>
      error.status < 400 ||
      error.status >= 500 ||
      _temporaryClientErrors.contains(error.status);

  /// The account hash attached when the purchase was started in this app.
  String? _purchaseAccountToken(PurchaseDetails purchase) {
    final token = switch (purchase) {
      GooglePlayPurchaseDetails() =>
        purchase.billingClientPurchase.obfuscatedAccountId,
      SK2PurchaseDetails() => purchase.appAccountToken,
      _ => null,
    };
    return token == null || token.isEmpty ? null : token.toLowerCase();
  }

  void _finishPaying(StorePurchaseNotice? notice) {
    _paying = false;
    _switchingPlan = false;
    if (notice != null) _notice = notice;
    notifyListeners();
  }
}
