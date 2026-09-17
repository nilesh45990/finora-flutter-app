import 'package:flutter/material.dart';

import 'constants/branding.dart';
import 'pages/accounts_page.dart';
import 'pages/budget_add_page.dart';
import 'pages/budget_page.dart';
import 'pages/change_password_page.dart';
import 'pages/dashboard_page.dart';
import 'pages/edit_profile_page.dart';
import 'pages/forgot_password_page.dart';
import 'pages/login_page.dart';
import 'pages/settings_page.dart';
import 'pages/signup_page.dart';
import 'pages/transaction_add_page.dart';
import 'pages/transaction_edit_page.dart';
import 'pages/transactions_page.dart';
import 'pages/verify_email_page.dart';
import 'services/auth_api.dart';
import 'services/dashboard_api.dart';
import 'state/period.dart';
import 'theme/app_colors.dart';
import 'theme/app_theme.dart';
import 'utils/navigation.dart';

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
        '/accounts': (_) => const AccountsPage(),
        '/transactions': (_) => const TransactionsPage(),
        '/settings': (_) => const SettingsPage(),
        '/edit-profile': (_) => const EditProfilePage(),
        '/change-password': (_) => const ChangePasswordPage(),
        '/transaction-add': (_) => const TransactionAddPage(),
        '/budget': (_) => const BudgetPage(),
        '/budget-add': (_) => const BudgetAddPage(),
        '/budget-edit': (context) {
          final budget = ModalRoute.of(context)?.settings.arguments;
          if (budget is! BudgetRow) {
            return Scaffold(
              appBar: AppBar(
                leading: Builder(
                  builder: (context) => IconButton(
                    onPressed: () => goBackOrTo(context, '/budget'),
                    tooltip: 'Back',
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                ),
                title: const Text('Budget'),
              ),
              body: const Center(child: Text('Invalid budget')),
            );
          }
          return BudgetEditPage(budget: budget);
        },
        '/transaction-edit': (context) {
          final txn = ModalRoute.of(context)?.settings.arguments;
          if (txn is! TransactionDetail) {
            return Scaffold(
              appBar: AppBar(
                leading: Builder(
                  builder: (context) => IconButton(
                    onPressed: () => goBackOrTo(context, '/transactions'),
                    tooltip: 'Back',
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                ),
                title: const Text('Transaction'),
              ),
              body: const Center(child: Text('Invalid transaction')),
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
