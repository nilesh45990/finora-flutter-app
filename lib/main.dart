import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'constants/api.dart';
import 'offline/offline_sync.dart';

import 'dart:async';

import 'constants/branding.dart';
import 'constants/features.dart';
import 'pages/about_legal_page.dart';
import 'pages/accounts_page.dart';
import 'pages/budget_add_page.dart';
import 'pages/budget_page.dart';
import 'pages/categories_page.dart';
import 'pages/category_add_page.dart';
import 'pages/category_edit_page.dart';
import 'pages/chat_transactions_page.dart';
import 'pages/change_password_page.dart';
import 'pages/dashboard_page.dart';
import 'pages/delete_account_page.dart';
import 'pages/edit_profile_page.dart';
import 'pages/forgot_password_page.dart';
import 'pages/goal_add_page.dart';
import 'pages/goal_edit_page.dart';
import 'pages/goals_page.dart';
import 'pages/insights_page.dart';
import 'pages/imported_transactions_page.dart';
import 'pages/investments_page.dart';
import 'pages/legal_document_page.dart';
import 'pages/login_page.dart';
import 'pages/liabilities_page.dart';
import 'pages/liability_add_page.dart';
import 'pages/liability_edit_page.dart';
import 'pages/notification_settings_page.dart';
import 'pages/notifications_page.dart';
import 'pages/onboarding_page.dart';
import 'pages/premium_page.dart';
import 'pages/recurring_payments_page.dart';
import 'pages/reports_page.dart';
import 'services/onboarding_progress.dart';
import 'pages/security_settings_page.dart';
import 'pages/settings_page.dart';
import 'pages/sms_import_settings_page.dart';
import 'pages/signup_page.dart';
import 'pages/transaction_add_page.dart';
import 'pages/transaction_edit_page.dart';
import 'pages/transactions_page.dart';
import 'pages/verify_email_page.dart';
import 'services/auth_api.dart';
import 'services/categories_api.dart';
import 'services/crash_reporting.dart';
import 'services/dashboard_api.dart';
import 'services/goals_api.dart';
import 'services/liabilities_api.dart';
import 'services/storage_rename_migration.dart';
import 'services/store_purchases.dart';
import 'state/period.dart';
import 'theme/app_colors.dart';
import 'theme/app_theme.dart';
import 'utils/navigation.dart';
import 'widgets/app_lock_gate.dart';
import 'widgets/build_configuration_error.dart';
import 'widgets/storage_migration_error.dart';

final navigatorKey = GlobalKey<NavigatorState>();
final _sessionRouteObserver = _SessionRouteObserver();

class _SessionRouteObserver extends NavigatorObserver {
  Route<dynamic>? topRoute;

  @override
  void didChangeTop(Route<dynamic> topRoute, Route<dynamic>? previousTopRoute) {
    this.topRoute = topRoute;
  }
}

Future<void> _resumeAfterUnlock() async {
  try {
    await resumeOfflineLogin();
  } catch (error) {
    offlineSyncStatus.value = 'Could not resume the saved session: $error';
  }
}

const _messageSyncChannel = MethodChannel('com.hisabniti.app/message_sync');
String? _pendingNativeRoute;
bool _startupResolved = false;
final _crashScreenObserver = CrashScreenObserver();

const _verificationLinkHost = 'hisabniti.com';
const _verificationPath = '/verify-email';

String? _verificationTokenFromLink(String? name) {
  if (name == null) return null;
  try {
    final uri = Uri.parse(name);
    final isVerifiedHost =
        uri.scheme == 'https' &&
        uri.host == _verificationLinkHost &&
        (!uri.hasPort || uri.port == 443);
    final isLocalPath = !uri.hasScheme && !uri.hasAuthority;
    if ((!isVerifiedHost && !isLocalPath) || uri.path != _verificationPath) {
      return null;
    }
    final token = uri.queryParameters['token'];
    return token == null || token.isEmpty ? null : token;
  } on FormatException {
    return null;
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (kReleaseMode) {
    // Stop here so a wrongly built release never sends passwords to the wrong place.
    final problems = ApiConfig.releaseProblems();
    if (problems.isNotEmpty) {
      runApp(BuildConfigurationError(problems: problems));
      return;
    }
  }
  await startCrashReporting();
  await _openApp();
}

Future<void> _openApp() async {
  try {
    await migrateRenamedStorage();
  } catch (error) {
    debugPrint('Saved data was not moved: ${error.runtimeType}');
    runApp(StorageMigrationError(onRetry: () => unawaited(_openApp())));
    return;
  }
  if (smsImportFeatureEnabled) await _listenForMessageSyncNavigation();
  storePurchases.followSession();
  runApp(const OfflineSyncLifecycle(child: HisabnitiApp()));
}

Future<void> _listenForMessageSyncNavigation() async {
  _messageSyncChannel.setMethodCallHandler((call) async {
    if (call.method != 'openNavigationRoute') return;
    final route = call.arguments?.toString();
    if (route != '/message-imports') return;
    _openNativeRoute(route!);
    await _messageSyncChannel.invokeMethod<void>('clearPendingNavigationRoute');
  });
  try {
    final route = await _messageSyncChannel.invokeMethod<String>(
      'takePendingNavigationRoute',
    );
    if (route == '/message-imports') _pendingNativeRoute = route;
  } on MissingPluginException {
    // Message-sync navigation is Android-only.
  }
}

void _openNativeRoute(String route) {
  if (!_startupResolved) {
    _pendingNativeRoute = route;
    return;
  }
  navigatorKey.currentState?.pushNamed(route);
}

/// Route table mirroring the web router in finora-web/src/App.tsx.
/// Launch opens the local vault first. Login is optional.
class HisabnitiApp extends StatelessWidget {
  const HisabnitiApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: Branding.productName,
      debugShowCheckedModeBanner: false,
      navigatorKey: navigatorKey,
      navigatorObservers: [_crashScreenObserver, _sessionRouteObserver],
      onGenerateInitialRoutes: (name) => [
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: '/'),
          builder: (_) =>
              _StartupGate(verificationToken: _verificationTokenFromLink(name)),
        ),
      ],
      onGenerateRoute: (settings) {
        final token = _verificationTokenFromLink(settings.name);
        if (token == null) return null;
        return MaterialPageRoute<void>(
          settings: const RouteSettings(name: _verificationPath),
          builder: (_) => VerifyEmailPage(email: '', token: token),
        );
      },
      theme: AppTheme.light(),
      builder: (context, child) => MediaQuery.withClampedTextScaling(
        maxScaleFactor: AppTextSizes.maxTextScale,
        child: AppLockGate(
          onUnlocked: _resumeAfterUnlock,
          onSignedOut: () => navigatorKey.currentState?.pushNamedAndRemoveUntil(
            '/dashboard',
            (_) => false,
          ),
          onForgotPin: () => navigatorKey.currentState?.pushNamedAndRemoveUntil(
            '/login',
            (_) => false,
          ),
          child: child ?? const SizedBox.shrink(),
        ),
      ),
      routes: {
        '/login': (_) => const LoginPage(),
        '/signup': (_) => const SignupPage(),
        '/forgot-password': (_) => const ForgotPasswordPage(),
        '/verify-email': (context) {
          final args = ModalRoute.of(context)?.settings.arguments;
          final email = args is Map ? args['email']?.toString() ?? '' : '';
          final token = args is Map ? args['token']?.toString() ?? '' : '';
          return VerifyEmailPage(email: email, token: token);
        },
        '/dashboard': (_) => const DashboardPage(),
        '/onboarding': (_) => const OnboardingPage(),
        '/accounts': (_) => const AccountsPage(),
        '/categories': (_) => const CategoriesPage(),
        '/chat-transactions': (_) => const ChatTransactionsPage(),
        '/category-add': (_) => const CategoryAddPage(),
        '/category-edit': (context) {
          final category = ModalRoute.of(context)?.settings.arguments;
          if (category is! Category || !category.isCustom) {
            return const Scaffold(
              body: Center(child: Text('Invalid custom category')),
            );
          }
          return CategoryEditPage(category: category);
        },
        '/liabilities': (_) => const LiabilitiesPage(),
        '/liability-add': (_) => const LiabilityAddPage(),
        '/liability-edit': (context) {
          final liability = ModalRoute.of(context)?.settings.arguments;
          if (liability is! Liability) {
            return Scaffold(
              appBar: AppBar(title: const Text('Loan or debt')),
              body: const Center(
                child: Text('This loan or debt is unavailable'),
              ),
            );
          }
          return LiabilityEditPage(liability: liability);
        },
        '/transactions': (_) => const TransactionsPage(),
        '/notifications': (_) => const NotificationsPage(),
        '/notification-settings': (_) => const NotificationSettingsPage(),
        '/premium': (_) => const PremiumPage(),
        '/recurring-payments': (_) => const RecurringPaymentsPage(),
        '/settings': (_) => const SettingsPage(),
        '/settings/security': (_) => const SecuritySettingsPage(),
        '/about': (_) => const AboutLegalPage(),
        '/privacy': (_) => LegalDocumentPage.privacy(),
        '/terms': (_) => LegalDocumentPage.terms(),
        if (smsImportFeatureEnabled) ...{
          '/sms-import-settings': (_) => const SmsImportSettingsPage(),
          '/message-imports': (_) => const ImportedTransactionsPage(),
        },
        '/edit-profile': (_) => const EditProfilePage(),
        '/change-password': (_) => const ChangePasswordPage(),
        '/delete-account': (_) => const DeleteAccountPage(),
        '/transaction-add': (_) => const TransactionAddPage(),
        '/budget': (_) => const BudgetPage(),
        '/budget-add': (_) => const BudgetAddPage(),
        '/goals': (context) {
          final arguments = ModalRoute.of(context)?.settings.arguments;
          final goalId = arguments is Map
              ? int.tryParse('${arguments['goalId'] ?? ''}')
              : null;
          return GoalsPage(initialGoalId: goalId);
        },
        '/insights': (_) => const InsightsPage(),
        '/investments': (_) => const InvestmentsPage(),
        '/reports': (_) => const ReportsPage(),
        '/goal-add': (_) => const GoalAddPage(),
        '/goal-edit': (context) {
          final goal = ModalRoute.of(context)?.settings.arguments;
          if (goal is! Goal) {
            return const Scaffold(body: Center(child: Text('Invalid goal')));
          }
          return GoalEditPage(goal: goal);
        },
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

/// Shows a splash while opening the local session, then routes to the dashboard.
/// App lock, when enabled, covers the dashboard until the PIN or biometrics succeed.
class _StartupGate extends StatefulWidget {
  final String? verificationToken;

  const _StartupGate({this.verificationToken});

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
    await bootstrapLocalSession();
    if (signedIn.value) {
      unawaited(isAuthenticated());
    }
    unawaited(startOfflineSession());
    final pendingOnboarding = signedIn.value && await hasPendingOnboarding();
    if (!mounted) return;
    final pendingRoute = _pendingNativeRoute;
    _pendingNativeRoute = null;
    _startupResolved = true;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) {
      Navigator.of(context).removeRoute(route);
      return;
    }
    if (widget.verificationToken != null) {
      Navigator.of(context).pushReplacementNamed(
        _verificationPath,
        arguments: {'token': widget.verificationToken},
      );
      return;
    }
    Navigator.of(context).pushReplacementNamed(
      signedIn.value && pendingRoute == '/message-imports'
          ? pendingRoute!
          : pendingOnboarding
          ? '/onboarding'
          : '/dashboard',
    );
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: AppColors.shellBackground,
      body: Center(child: CircularProgressIndicator(color: AppColors.primary)),
    );
  }
}
