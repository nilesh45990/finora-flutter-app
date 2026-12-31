import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher_string.dart';

import '../constants/branding.dart';
import '../services/account_deletion.dart';
import '../services/auth_api.dart';
import '../theme/app_colors.dart';
import '../utils/haptics.dart';
import '../utils/navigation.dart';
import '../widgets/dashboard_widgets.dart';

const _deletedItems = [
  'Your profile, sign-in details, and registered devices',
  'Accounts, transactions, categories, budgets, goals, loans, and recurring payments',
  'Chat drafts, scanned receipts, insights, and notifications',
  'Plan, AI-credit, and payment history stored by ${Branding.productName}',
];

class DeleteAccountPage extends StatefulWidget {
  const DeleteAccountPage({super.key});

  @override
  State<DeleteAccountPage> createState() => _DeleteAccountPageState();
}

class _DeleteAccountPageState extends State<DeleteAccountPage> {
  final _passwordCtrl = TextEditingController();
  bool _showPassword = false;
  bool _deleting = false;
  String? _error;

  @override
  void dispose() {
    _passwordCtrl.dispose();
    super.dispose();
  }

  bool get _canSubmit => _passwordCtrl.text.isNotEmpty && !_deleting;

  Future<void> _openStoreSubscriptions(String url) async {
    var opened = false;
    try {
      opened = await launchUrlString(url, mode: LaunchMode.externalApplication);
    } catch (_) {
      // The message below covers both a refusal and a platform error.
    }
    if (opened || !mounted) return;
    setState(
      () => _error = 'Could not open your app store subscription settings.',
    );
  }

  Future<void> _confirmAndDelete() async {
    if (!_canSubmit) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete your account?'),
        content: Text(
          'Your account and all financial records will be permanently deleted. This cannot be undone.',
          style: ink(AppTextSizes.label, color: AppColors.bodyText),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep account'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            child: const Text('Delete forever'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _deleting = true;
      _error = null;
    });
    try {
      await deleteAccount(_passwordCtrl.text);
      if (!mounted) return;
      AppHaptics.destructive();
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pushNamedAndRemoveUntil('/login', (_) => false);
      messenger.showSnackBar(
        const SnackBar(content: Text('Your account was deleted.')),
      );
    } on ApiException catch (err) {
      if (!mounted) return;
      setState(() {
        _deleting = false;
        _error = err.message.isEmpty
            ? 'Could not delete your account. Please try again.'
            : err.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _deleting = false;
        _error = 'Could not delete your account. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final storeUrl = storeSubscriptionsUrl();
    return PopScope(
      canPop: !_deleting,
      child: Scaffold(
        backgroundColor: AppColors.pageBackground,
        appBar: AppBar(
          backgroundColor: AppColors.pageBackground,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          centerTitle: true,
          leading: IconButton(
            onPressed: _deleting
                ? null
                : () => goBackOrTo(context, '/settings'),
            tooltip: 'Back',
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          title: Text(
            'Delete account',
            style: ink(AppTextSizes.title, weight: FontWeight.w600),
          ),
        ),
        body: SafeArea(
          top: false,
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _deletedDataCard(),
                    const SizedBox(height: 16),
                    _subscriptionCard(storeUrl),
                    const SizedBox(height: 16),
                    _confirmationCard(),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _deletedDataCard() => FinCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'This is permanent',
          style: ink(AppTextSizes.bodyLarge, weight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        Text(
          'We cannot restore your account or records after deletion. We will delete:',
          style: muted(AppTextSizes.small),
        ),
        const SizedBox(height: 12),
        for (final item in _deletedItems)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.remove_circle_outline_rounded,
                  size: 18,
                  color: AppColors.dangerInk,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    item,
                    style: ink(AppTextSizes.small, color: AppColors.bodyText),
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );

  Widget _subscriptionCard(String? storeUrl) => FinCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Cancel your store subscription first',
          style: ink(AppTextSizes.bodyLarge, weight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        Text(
          'Deleting your account does not cancel a subscription bought through the App Store or Google Play. The store will keep charging you until you cancel it there. A subscription bought on our website is cancelled automatically.',
          style: muted(AppTextSizes.small),
        ),
        if (storeUrl != null) ...[
          const SizedBox(height: 14),
          OutlinedButton.icon(
            onPressed: _deleting
                ? null
                : () => _openStoreSubscriptions(storeUrl),
            icon: const Icon(Icons.open_in_new_rounded),
            label: const Text('Manage store subscription'),
          ),
        ],
      ],
    ),
  );

  Widget _confirmationCard() => FinCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Confirm with your password',
          style: ink(AppTextSizes.bodyLarge, weight: FontWeight.w600),
        ),
        const SizedBox(height: 14),
        if (_error != null) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.dangerSoft,
              borderRadius: AppRadii.control,
              border: Border.all(color: AppColors.dangerBorder),
            ),
            child: Text(
              _error!,
              style: textStyle(
                AppTextSizes.small,
                weight: FontWeight.w600,
                color: AppColors.dangerInk,
              ),
            ),
          ),
          const SizedBox(height: 14),
        ],
        TextField(
          controller: _passwordCtrl,
          enabled: !_deleting,
          autofillHints: const [AutofillHints.password],
          obscureText: !_showPassword,
          autocorrect: false,
          enableSuggestions: false,
          textInputAction: TextInputAction.done,
          onChanged: (_) => setState(() => _error = null),
          onSubmitted: (_) => _confirmAndDelete(),
          style: ink(AppTextSizes.body),
          decoration: InputDecoration(
            labelText: 'Current password',
            suffixIcon: IconButton(
              tooltip: _showPassword ? 'Hide password' : 'Show password',
              icon: Icon(
                _showPassword
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
                size: 20,
                color: AppColors.muted,
              ),
              onPressed: () => setState(() => _showPassword = !_showPassword),
            ),
          ),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _canSubmit ? _confirmAndDelete : null,
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.danger,
            disabledBackgroundColor: AppColors.danger.withValues(alpha: .4),
            disabledForegroundColor: Colors.white,
            minimumSize: const Size.fromHeight(54),
            shape: RoundedRectangleBorder(borderRadius: AppRadii.card),
          ),
          child: _deleting
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Text('Delete my account'),
        ),
      ],
    ),
  );
}
