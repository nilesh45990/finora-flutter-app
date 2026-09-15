import 'package:flutter/material.dart';

/// Placeholder for the /verify-email route in web.
/// Web navigates here with `state: { email }` when login returns
/// EMAIL_NOT_VERIFIED.
class VerifyEmailPage extends StatelessWidget {
  final String email;

  const VerifyEmailPage({super.key, required this.email});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Verify email')),
      body: Center(
        child: Text(
          email.isEmpty
              ? 'Check your inbox for a verification link.'
              : 'Verify $email — check your inbox for a link.',
          textAlign: TextAlign.center,
        ),
      ),
    );
  }
}
