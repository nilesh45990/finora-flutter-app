// ignore_for_file: non_constant_identifier_names

import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

typedef RazorpayWebSuccess = void Function(Map<String, dynamic> response);
typedef RazorpayWebFailure = void Function(String message);

const String _checkoutScriptId = 'finora-razorpay-checkout';
const String _checkoutScriptUrl =
    'https://checkout.razorpay.com/v1/checkout.js';

Future<void>? _scriptLoad;

@JS('Razorpay')
extension type _Razorpay._(JSObject _) implements JSObject {
  external _Razorpay(JSObject options);
  external void open();
  external void on(String event, JSFunction callback);
}

extension type _CheckoutOptions._(JSObject _) implements JSObject {
  external set handler(JSFunction value);
  external set modal(JSObject value);
}

extension type _CheckoutModal._(JSObject _) implements JSObject {
  external set ondismiss(JSFunction value);
}

extension type _CheckoutResponse._(JSObject _) implements JSObject {
  external String? get razorpay_subscription_id;
  external String? get razorpay_payment_id;
  external String? get razorpay_signature;
  external _CheckoutFailureDetail? get error;
}

extension type _CheckoutFailureDetail._(JSObject _) implements JSObject {
  external String? get description;
}

Future<void> _loadCheckoutScript() {
  if (_scriptLoad != null) return _scriptLoad!;

  final completer = Completer<void>();
  _scriptLoad = completer.future;
  final script = web.HTMLScriptElement()
    ..id = _checkoutScriptId
    ..src = _checkoutScriptUrl
    ..async = true
    ..onload = ((web.Event _) => completer.complete()).toJS
    ..onerror = ((web.Event _) => completer.completeError(
      StateError('Could not load Razorpay Checkout'),
    )).toJS;
  web.document.head?.append(script);
  return completer.future;
}

Future<bool> openRazorpayWebCheckout({
  required Map<String, dynamic> options,
  required RazorpayWebSuccess onSuccess,
  required RazorpayWebFailure onFailure,
  required void Function() onDismiss,
}) async {
  await _loadCheckoutScript();
  final jsOptions = _CheckoutOptions._(options.jsify()! as JSObject);
  jsOptions.handler = ((JSObject response) {
    final checkoutResponse = _CheckoutResponse._(response);
    onSuccess({
      'razorpay_subscription_id': checkoutResponse.razorpay_subscription_id,
      'razorpay_payment_id': checkoutResponse.razorpay_payment_id,
      'razorpay_signature': checkoutResponse.razorpay_signature,
    });
  }).toJS;

  final modal = _CheckoutModal._(JSObject());
  modal.ondismiss = (() => onDismiss()).toJS;
  jsOptions.modal = modal;

  final checkout = _Razorpay(jsOptions);
  checkout.on(
    'payment.failed',
    ((JSObject response) {
      final description = _CheckoutResponse._(response).error?.description;
      onFailure(
        description?.isNotEmpty == true
            ? description!
            : 'Subscription authorisation failed. Please try again.',
      );
    }).toJS,
  );
  checkout.open();
  return true;
}
