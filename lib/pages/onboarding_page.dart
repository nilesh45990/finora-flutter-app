import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../constants/branding.dart';
import '../constants/features.dart';
import '../constants/api.dart';
import '../services/accounts_api.dart';
import '../services/auth_api.dart';
import '../services/dashboard_api.dart' show AccountOption, fetchAccounts;
import '../services/message_sync_api.dart';
import '../services/onboarding_progress.dart';
import '../theme/app_colors.dart';
import '../widgets/dashboard_widgets.dart';

enum _OnboardingStep { account, method }

class OnboardingPage extends StatefulWidget {
  const OnboardingPage({super.key});

  @override
  State<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends State<OnboardingPage> {
  final _formKey = GlobalKey<FormState>();
  final _accountName = TextEditingController(text: 'Main account');
  final _balance = TextEditingController();
  String _accountType = 'bank';
  _OnboardingStep _step = _OnboardingStep.account;
  bool _loading = true;
  bool _saving = false;
  String? _error;

  bool get _supportsSms =>
      smsImportFeatureEnabled &&
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _accountName.dispose();
    _balance.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final results = await Future.wait([
        fetchAccounts(),
        getOnboardingStage(),
        loadOnboardingAccountDraft(),
      ]);
      if (!mounted) return;
      final accounts = results[0] as List<AccountOption>;
      final stage = results[1] as String?;
      final draft = results[2] as OnboardingAccountDraft;
      if (accounts.isNotEmpty && stage != 'method') {
        await completeOnboarding();
        if (!mounted) return;
        Navigator.of(context).pushReplacementNamed('/dashboard');
        return;
      }
      _accountName.text = draft.name;
      _balance.text = draft.balance;
      setState(() {
        _accountType = const ['bank', 'cash', 'wallet'].contains(draft.type)
            ? draft.type
            : 'bank';
        _step = accounts.isNotEmpty
            ? _OnboardingStep.method
            : _OnboardingStep.account;
        _loading = false;
      });
      if (accounts.isEmpty && stage == null) {
        await saveOnboardingStage('account');
        await _recordEvent('onboarding_started');
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error is ApiException
            ? error.message
            : 'Could not prepare onboarding.';
        _loading = false;
      });
    }
  }

  Future<void> _saveDraft() => saveOnboardingAccountDraft(
    OnboardingAccountDraft(
      name: _accountName.text.trim(),
      type: _accountType,
      balance: _balance.text.trim(),
    ),
  );

  Future<void> _createMainAccount() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await _saveDraft();
      await createAccount({
        'name': _accountName.text.trim(),
        'type': _accountType,
        'balance': double.parse(_balance.text.trim()),
        'is_default': true,
      });
      await saveOnboardingStage('method');
      await _recordEvent('first_account_created');
      if (!mounted) return;
      setState(() => _step = _OnboardingStep.method);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error is ApiException
            ? error.message
            : 'Could not create the main account.';
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _importFromSms() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await _recordEvent('sms_selected');
      await requestMessageSyncNotificationPermission();
      await setAutomaticMessageSyncEnabled(true);
      final summary = await syncFinancialMessages();
      await _recordEvent('sms_scan_completed');
      await completeOnboarding();
      if (!mounted) return;
      if (summary.drafted + summary.needsReview > 0) {
        Navigator.of(context).pushReplacementNamed('/message-imports');
      } else {
        await _recordEvent('first_dashboard_viewed');
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'No recent completed financial transactions were found. You can add one manually any time.',
            ),
          ),
        );
        Navigator.of(context).pushReplacementNamed('/dashboard');
      }
    } on PlatformException catch (error) {
      if (mounted) {
        setState(
          () => _error = error.message ?? 'SMS permission was not granted.',
        );
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error is ApiException
              ? error.message
              : 'Could not scan recent financial messages.';
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _continueManually() async {
    await _recordEvent('manual_selected');
    if (!mounted) return;
    final created = await Navigator.of(context).pushNamed('/transaction-add');
    if (created != true || !mounted) return;
    await _recordEvent('first_dashboard_viewed');
    await completeOnboarding();
    if (mounted) Navigator.of(context).pushReplacementNamed('/dashboard');
  }

  Future<void> _skipForNow() async {
    await _recordEvent('first_dashboard_viewed');
    await completeOnboarding();
    if (mounted) Navigator.of(context).pushReplacementNamed('/dashboard');
  }

  String? _requiredText(String? value) =>
      value == null || value.trim().isEmpty ? 'Enter an account name' : null;

  String? _money(String? value) {
    final parsed = double.tryParse(value?.trim() ?? '');
    return parsed == null || !parsed.isFinite || parsed < 0
        ? 'Enter a balance of zero or more'
        : null;
  }

  Future<void> _recordEvent(String eventName) async {
    try {
      await apiPost('${ApiConfig.apiBase}/api/v1/users/onboarding-events', {
        'event_name': eventName,
        'platform': switch (defaultTargetPlatform) {
          TargetPlatform.android => 'android',
          TargetPlatform.iOS => 'ios',
          _ => 'web',
        },
      });
    } catch (_) {
      // Funnel measurement must never block account creation or permission choices.
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return Scaffold(
      backgroundColor: AppColors.shellBackground,
      appBar: AppBar(
        title: Text('Set up ${Branding.productName}'),
        automaticallyImplyLeading: false,
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: FinCard(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  child: _step == _OnboardingStep.account
                      ? _accountStep()
                      : _methodStep(),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _accountStep() => Form(
    key: _formKey,
    child: Column(
      key: const ValueKey('account-step'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _progress(1, '1 of 2'),
        const SizedBox(height: 16),
        Text(
          'Start with the account you use most',
          style: ink(AppTextSizes.title, weight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Text(
          'Enter the balance shown by your bank, cash wallet, or payment wallet today. This gives you a useful dashboard immediately.',
          style: muted(AppTextSizes.body),
        ),
        const SizedBox(height: 22),
        TextFormField(
          controller: _accountName,
          enabled: !_saving,
          decoration: const InputDecoration(labelText: 'Account name'),
          validator: _requiredText,
          onChanged: (_) => _saveDraft(),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: _accountType,
          decoration: const InputDecoration(labelText: 'Account type'),
          items: const [
            DropdownMenuItem(value: 'bank', child: Text('Bank')),
            DropdownMenuItem(value: 'cash', child: Text('Cash')),
            DropdownMenuItem(value: 'wallet', child: Text('Wallet')),
          ],
          onChanged: _saving
              ? null
              : (value) {
                  setState(() => _accountType = value ?? 'bank');
                  _saveDraft();
                },
        ),
        const SizedBox(height: 12),
        TextFormField(
          controller: _balance,
          enabled: !_saving,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'Current balance (₹)'),
          validator: _money,
          onChanged: (_) => _saveDraft(),
        ),
        _errorMessage(),
        const SizedBox(height: 22),
        FilledButton(
          onPressed: _saving ? null : _createMainAccount,
          child: Text(_saving ? 'Creating account…' : 'Continue'),
        ),
        TextButton(
          onPressed: _saving ? null : _skipForNow,
          child: const Text('Skip for now'),
        ),
      ],
    ),
  );

  Widget _methodStep() => Column(
    key: const ValueKey('method-step'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _progress(2, '2 of 2'),
      const SizedBox(height: 16),
      Text(
        'How would you like to begin?',
        style: ink(AppTextSizes.title, weight: FontWeight.w700),
      ),
      const SizedBox(height: 8),
      Text(
        'You can change this later. A starter budget is optional and can be created after ${Branding.productName} understands your spending.',
        style: muted(AppTextSizes.body),
      ),
      if (_supportsSms) ...[
        const SizedBox(height: 20),
        _privacyCard(),
        const SizedBox(height: 12),
        _choice(
          icon: Icons.sms_outlined,
          title: 'Import recent transactions from SMS',
          subtitle: 'Scan only the last 7 days and review every result before it enters your records.',
          primary: true,
          onTap: _saving ? null : _importFromSms,
        ),
      ],
      const SizedBox(height: 10),
      _choice(
        icon: Icons.edit_note_rounded,
        title: 'Add a transaction manually',
        subtitle: 'Enter your first income or expense yourself.',
        onTap: _saving ? null : _continueManually,
      ),
      _errorMessage(),
      const SizedBox(height: 12),
      TextButton(
        onPressed: _saving ? null : _skipForNow,
        child: const Text('Skip for now and view dashboard'),
      ),
    ],
  );

  Widget _privacyCard() => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: AppColors.primarySoft,
      borderRadius: AppRadii.control,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Before Android asks for access',
          style: ink(AppTextSizes.body, weight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Text(
          '${Branding.productName} reads recent financial SMS to identify completed transactions. OTPs, failed payments, reminders, and promotions are filtered out. The full SMS is not retained by the server; only redacted and structured import details are stored.',
          style: muted(AppTextSizes.small),
        ),
      ],
    ),
  );

  Widget _choice({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback? onTap,
    bool primary = false,
  }) => Material(
    color: primary
        ? AppColors.primary.withValues(alpha: .06)
        : AppColors.surfaceSubtle,
    borderRadius: AppRadii.control,
    child: InkWell(
      onTap: onTap,
      borderRadius: AppRadii.control,
      child: Container(
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          borderRadius: AppRadii.control,
          border: Border.all(
            color: primary ? AppColors.primary : AppColors.line,
          ),
        ),
        child: Row(
          children: [
            Icon(icon, color: AppColors.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: ink(AppTextSizes.body, weight: FontWeight.w700),
                  ),
                  const SizedBox(height: 3),
                  Text(subtitle, style: muted(AppTextSizes.small)),
                ],
              ),
            ),
            if (_saving && primary)
              const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else
              const Icon(Icons.chevron_right_rounded, color: AppColors.muted),
          ],
        ),
      ),
    ),
  );

  Widget _progress(int step, String label) => Row(
    children: [
      Expanded(child: LinearProgressIndicator(value: step / 2)),
      const SizedBox(width: 12),
      Text(label, style: muted(AppTextSizes.small)),
    ],
  );

  Widget _errorMessage() => _error == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Text(
            _error!,
            style: textStyle(AppTextSizes.small, color: AppColors.dangerInk),
          ),
        );
}
