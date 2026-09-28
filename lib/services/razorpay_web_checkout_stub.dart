typedef RazorpayWebSuccess = void Function(Map<String, dynamic> response);
typedef RazorpayWebFailure = void Function(String message);

Future<bool> openRazorpayWebCheckout({
  required Map<String, dynamic> options,
  required RazorpayWebSuccess onSuccess,
  required RazorpayWebFailure onFailure,
  required void Function() onDismiss,
}) async => false;
