import 'package:flutter/material.dart';

/// Returns to the previous screen when possible, or opens [fallbackRoute]
/// when the current screen was entered directly (for example, by a deep link).
void goBackOrTo(BuildContext context, String fallbackRoute) {
  final navigator = Navigator.of(context);
  if (navigator.canPop()) {
    navigator.pop();
    return;
  }
  navigator.pushNamedAndRemoveUntil(fallbackRoute, (_) => false);
}
