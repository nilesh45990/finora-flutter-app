import 'package:flutter/material.dart';

import 'constants/branding.dart';
import 'pages/dashboard_page.dart';
import 'pages/forgot_password_page.dart';
import 'pages/login_page.dart';
import 'pages/signup_page.dart';
import 'pages/transaction_add_page.dart';
import 'pages/transaction_edit_page.dart';
import 'pages/transactions_page.dart';
import 'pages/verify_email_page.dart';
import 'services/dashboard_api.dart';
import 'services/auth_api.dart';
import 'state/period.dart';
import 'theme/app_colors.dart';
import 'theme/app_theme.dart';

final navigatorKey = GlobalKey<NavigatorState>();

void main() {
  runApp(const FinoraApp());
}

/// Route table mirroring the web router in finora-web/src/App.tsx.
/// `/dashboard` is the authenticated home; anything unauthenticated
/// starts at `/login`.
class FinoraApp extends StatelessWidget {
  const FinoraApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: Branding.productName,
      debugShowCheckedModeBanner: false,
      navigatorKey: navigatorKey,
      theme: AppTheme.light(),
      home: const _StartupGate(),
      routes: {
        '/login': (_) => const LoginPage(),
        '/signup': (_) => const SignupPage(),
        '/forgot-password': (_) => const ForgotPasswordPage(),
        '/verify-email': (context) {
          final args = ModalRoute.of(context)?.settings.arguments;
          final email = args is Map ? args['email']?.toString() ?? '' : '';
          return VerifyEmailPage(email: email);
        },
        '/dashboard': (_) => const DashboardPage(),
        '/transactions': (_) => const TransactionsPage(),
        '/transaction-add': (_) => const TransactionAddPage(),
        '/transaction-edit': (context) {
          final txn = ModalRoute.of(context)?.settings.arguments;
          if (txn is! TransactionDetail) {
            return const Scaffold(
              body: Center(child: Text('Invalid transaction')),
            );
          }
          return TransactionEditPage(txn: txn);
        },
      },
    );
  }
}

/// Shows a splash while checking the stored token, then routes to the
/// dashboard when authenticated or login otherwise (like the web's
/// protected routes + `isAuthenticated()` check).
class _StartupGate extends StatefulWidget {
  const _StartupGate();

  @override
  State<_StartupGate> createState() => _StartupGateState();
}

class _StartupGateState extends State<_StartupGate> {
  @override
  void initState() {
    super.initState();
    _resolve();
  }

  Future<void> _resolve() async {
    await periodStore.load();
    final authed = await isAuthenticated();
    if (!mounted) return;
    Navigator.of(context)
        .pushReplacementNamed(authed ? '/dashboard' : '/login');
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: AppColors.shellBackground,
      body: Center(child: CircularProgressIndicator(color: AppColors.primary)),
    );
  }
}
