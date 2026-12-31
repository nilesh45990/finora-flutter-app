import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../services/auth_api.dart';
import '../services/notifications_api.dart';
import '../theme/app_colors.dart';
import '../utils/navigation.dart';
import '../widgets/dashboard_widgets.dart';

class NotificationSettingsPage extends StatefulWidget {
  const NotificationSettingsPage({super.key});

  @override
  State<NotificationSettingsPage> createState() =>
      _NotificationSettingsPageState();
}

class _NotificationSettingsPageState extends State<NotificationSettingsPage> {
  NotificationPreferences? _preferences;
  String? _error;
  bool _loading = true;
  String? _savingType;

  static const _descriptions = <String, String>{
    'budget_warning': 'Alerts when a category is close to or over budget.',
    'goal_reminder': 'Helpful reminders to keep your goals on track.',
    'savings_milestone': 'Celebrate progress as your savings grow.',
    'salary_received': 'Know when income is detected in your account.',
    'upcoming_bills': 'Reminders before recurring bills are due.',
    'spending_spike': 'A heads-up when spending is unusually high.',
    'cash_flow_warning': 'Warnings when your projected balance looks low.',
    'review_available': 'Updates when a new financial review is ready.',
    'transaction_auto_created':
        'Confirm when recurring or imported activity creates a transaction.',
    'data_quality_warning':
        'Know when missing categories make financial totals incomplete.',
  };

  static const _icons = <String, IconData>{
    'budget_warning': Icons.account_balance_wallet_outlined,
    'goal_reminder': Icons.flag_outlined,
    'savings_milestone': Icons.savings_outlined,
    'salary_received': Icons.payments_outlined,
    'upcoming_bills': Icons.event_repeat_outlined,
    'spending_spike': Icons.trending_up_rounded,
    'cash_flow_warning': Icons.waterfall_chart_outlined,
    'review_available': Icons.insights_outlined,
    'transaction_auto_created': Icons.autorenew_rounded,
    'data_quality_warning': Icons.rule_folder_outlined,
  };

  @override
  void initState() {
    super.initState();
    _loadPreferences();
  }

  Future<void> _loadPreferences() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final preferences = await getNotificationPreferences();
      if (!mounted) return;
      setState(() => _preferences = preferences);
    } catch (error) {
      if (!mounted) return;
      setState(
        () => _error = error is ApiException && error.message.isNotEmpty
            ? error.message
            : 'Failed to load notification preferences.',
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _togglePreference(String type, bool enabled) async {
    final previous = _preferences;
    if (previous == null || _savingType != null) return;

    setState(() {
      _savingType = type;
      _error = null;
      _preferences = NotificationPreferences(
        categories: {...previous.categories, type: enabled},
      );
    });
    try {
      final updated = await updateNotificationPreferences({type: enabled});
      if (!mounted) return;
      setState(() => _preferences = updated);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _preferences = previous;
        _error = error is ApiException && error.message.isNotEmpty
            ? error.message
            : 'Failed to save notification preference.';
      });
    } finally {
      if (mounted) setState(() => _savingType = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBackground,
      appBar: AppBar(
        backgroundColor: AppColors.pageBackground,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        systemOverlayStyle: SystemUiOverlayStyle.dark.copyWith(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: AppColors.card,
          systemNavigationBarIconBrightness: Brightness.dark,
        ),
        leading: IconButton(
          onPressed: () => goBackOrTo(context, '/settings'),
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back_rounded),
        ),
        title: Text(
          'Notification Settings',
          style: textStyle(
            AppTextSizes.title,
            weight: FontWeight.w600,
            color: AppColors.ink,
          ),
        ),
      ),
      body: SafeArea(
        top: false,
        child: RefreshIndicator(
          onRefresh: _loadPreferences,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _introCard(),
                      const SizedBox(height: 20),
                      if (_error != null) ...[
                        _inlineAlert(_error!),
                        const SizedBox(height: 12),
                      ],
                      Text(
                        'NOTIFY ME ABOUT',
                        style: GoogleFonts.dmSans(
                          fontSize: AppTextSizes.caption,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 1.1,
                          color: AppColors.muted,
                        ),
                      ),
                      const SizedBox(height: 10),
                      _preferencesCard(),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _introCard() {
    final enabledCount =
        _preferences?.categories.values.where((enabled) => enabled).length ?? 0;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppColors.balanceGradientStart, AppColors.primaryStrong],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: AppRadii.card,
        boxShadow: const [
          BoxShadow(
            color: AppColors.primaryShadow,
            blurRadius: 20,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: .16),
              borderRadius: AppRadii.control,
            ),
            child: const Icon(
              Icons.notifications_active_outlined,
              color: Colors.white,
              size: 25,
            ),
          ),
          const SizedBox(width: 15),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Stay informed, not overwhelmed',
                  style: textStyle(
                    AppTextSizes.bodyLarge,
                    weight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _loading
                      ? 'Loading your preferences…'
                      : '$enabledCount of ${notificationTypes.length} alerts enabled',
                  style: GoogleFonts.dmSans(
                    fontSize: AppTextSizes.small,
                    height: 1.4,
                    color: Colors.white.withValues(alpha: .78),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _preferencesCard() {
    if (_loading) {
      return const FinCard(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 34),
          child: Center(
            child: CircularProgressIndicator(color: AppColors.primary),
          ),
        ),
      );
    }

    if (_preferences == null) {
      return FinCard(
        child: DashboardEmpty(
          icon: Icons.notifications_off_outlined,
          title: 'Preferences unavailable',
          description: 'Pull down to refresh or try again.',
          actionLabel: 'Try again',
          onAction: _loadPreferences,
        ),
      );
    }

    return FinCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (var index = 0; index < notificationTypes.length; index++) ...[
            _preferenceTile(notificationTypes[index]),
            if (index != notificationTypes.length - 1)
              const Divider(indent: 70, endIndent: 16),
          ],
        ],
      ),
    );
  }

  Widget _preferenceTile(String type) {
    final enabled = _preferences!.categories[type] ?? false;
    final saving = _savingType == type;
    return SwitchListTile(
      contentPadding: const EdgeInsets.fromLTRB(16, 8, 10, 8),
      secondary: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: enabled ? AppColors.primarySoft : AppColors.statBackground,
          borderRadius: AppRadii.control,
        ),
        child: Icon(
          _icons[type] ?? Icons.notifications_outlined,
          size: 20,
          color: enabled ? AppColors.primary : AppColors.muted,
        ),
      ),
      title: Text(
        notificationLabels[type] ?? type,
        style: ink(AppTextSizes.label, weight: FontWeight.w600),
      ),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Text(
          saving ? 'Saving…' : _descriptions[type] ?? '',
          style: muted(AppTextSizes.caption),
        ),
      ),
      value: enabled,
      activeThumbColor: Colors.white,
      activeTrackColor: AppColors.primary,
      inactiveThumbColor: AppColors.muted,
      inactiveTrackColor: AppColors.line,
      onChanged: _savingType == null
          ? (value) => _togglePreference(type, value)
          : null,
    );
  }

  Widget _inlineAlert(String message) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.dangerSoft,
        borderRadius: AppRadii.control,
        border: Border.all(color: AppColors.danger.withValues(alpha: .18)),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline, size: 18, color: AppColors.danger),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: textStyle(AppTextSizes.small, color: AppColors.dangerInk),
            ),
          ),
        ],
      ),
    );
  }
}
