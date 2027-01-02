import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher_string.dart';
import 'package:google_fonts/google_fonts.dart';

import '../constants/ai_consent.dart';
import 'debug_vault_page.dart';
import 'offline_sync_page.dart';
import '../constants/api.dart';
import '../constants/branding.dart';
import '../constants/features.dart';
import '../services/ai_consent_api.dart';
import '../services/auth_api.dart';
import '../services/message_sync_api.dart';
import '../services/profile_api.dart';
import '../theme/app_colors.dart';
import '../widgets/ai_consent_sheet.dart';
import '../widgets/app_shell.dart';
import '../widgets/dashboard_widgets.dart';

/// Port of finora-web/src/pages/Settings.tsx (+ Settings.css).
///
/// Account settings hub. Detailed notification preferences live on their
/// own screen so this page remains easy to scan.

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  UserProfile? _user;
  UserProfileDetail? _profile;
  String? _profileError;
  bool _profileLoading = true;
  bool? _smsImportEnabled;
  bool? _aiConsentGranted;
  bool _aiConsentSaving = false;
  String? _aiConsentError;

  @override
  void initState() {
    super.initState();
    _loadUser();
    _loadProfile();
    if (smsImportFeatureEnabled) _loadSmsImportStatus();
  }

  Future<void> _loadSmsImportStatus() async {
    try {
      final status = await getMessageSyncStatus();
      if (mounted) setState(() => _smsImportEnabled = status.enabled);
    } catch (_) {
      // Settings navigation remains usable if native status is unavailable.
    }
  }

  Future<void> _loadUser() async {
    try {
      final profile = await getCurrentUserProfile();
      if (mounted) setState(() => _user = profile);
    } catch (_) {}
  }

  Future<void> _loadProfile() async {
    setState(() {
      _profileLoading = true;
      _profileError = null;
    });
    try {
      final profile = await getUserProfile();
      if (!mounted) return;
      setState(() {
        _profile = profile;
        _aiConsentGranted = profile.aiConsentGranted;
      });
    } on ApiException catch (err) {
      if (!mounted) return;
      setState(() => _profileError = err.message);
    } catch (err) {
      if (!mounted) return;
      setState(() => _profileError = 'Could not load profile');
    } finally {
      if (mounted) setState(() => _profileLoading = false);
    }
  }

  Future<void> _editProfile() async {
    final saved = await Navigator.of(context).pushNamed('/edit-profile');
    if (saved == true && mounted) {
      await _loadProfile();
      await _loadUser();
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppShell(
      title: 'Settings',
      sub: 'Your account, security, and app preferences',
      selectedId: 'settings',
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          _profileSection(),
          if (!signedIn.value) ...[
            const SizedBox(height: 16),
            FinCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Using ${Branding.productName} as a guest',
                    style: ink(AppTextSizes.bodyLarge, weight: FontWeight.w600),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Your accounts, transactions, and budgets stay on this device. Sign in to back them up and use AI coaching.',
                    style: muted(AppTextSizes.small),
                  ),
                  const SizedBox(height: 14),
                  FilledButton(
                    onPressed: () => Navigator.of(context).pushNamed('/login'),
                    child: const Text('Sign in or create an account'),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          FinCard(
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const CircleAvatar(child: Icon(Icons.sync_rounded)),
              title: Text(
                'Offline sync',
                style: ink(AppTextSizes.bodyLarge, weight: FontWeight.w600),
              ),
              subtitle: const Text(
                'Local data, automatic sync and pending changes',
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const OfflineSyncPage(),
                ),
              ),
            ),
          ),
          if (kDebugMode) ...[
            const SizedBox(height: 16),
            FinCard(
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const CircleAvatar(child: Icon(Icons.storage_rounded)),
                title: Text(
                  'Debug vault',
                  style: ink(AppTextSizes.bodyLarge, weight: FontWeight.w600),
                ),
                subtitle: const Text('Inspect every row in the local database'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const DebugVaultPage(),
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          _securitySection(),
          const SizedBox(height: 16),
          _notificationsSection(),
          const SizedBox(height: 16),
          if (smsImportFeatureEnabled) ...[
            _smsImportSection(),
            const SizedBox(height: 16),
          ],
          _aiConsentSection(),
          const SizedBox(height: 16),
          _supportPrivacySection(),
          const SizedBox(height: 16),
          _aboutLegalSection(),
        ],
      ),
    );
  }

  Widget _profileSection() {
    final user = _user;
    final profile = _profile;
    return FinCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Profile',
            style: ink(AppTextSizes.bodyLarge, weight: FontWeight.w600),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Container(
                width: 54,
                height: 54,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    colors: [
                      AppColors.avatarGradientStart,
                      AppColors.avatarGradientEnd,
                    ],
                  ),
                ),
                child: Text(
                  user?.initials ?? 'U',
                  style: textStyle(
                    AppTextSizes.title,
                    weight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      user?.name ?? 'User',
                      overflow: TextOverflow.ellipsis,
                      style: ink(
                        AppTextSizes.bodyLarge,
                        weight: FontWeight.w600,
                      ),
                    ),
                    if ((user?.email.isNotEmpty == true))
                      Text(
                        user!.email,
                        overflow: TextOverflow.ellipsis,
                        style: muted(AppTextSizes.small),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (_profileLoading)
            Text('Loading profile…', style: muted(AppTextSizes.small))
          else if (_profileError != null)
            _inlineAlert(_profileError!)
          else if (profile != null)
            Text(
              'Currency: ${profile.currencyCode.isEmpty ? 'INR' : profile.currencyCode} · '
              'Timezone: ${profile.timezone.isEmpty ? 'Asia/Kolkata' : profile.timezone} · '
              'Salary cycle: ${profile.salaryCycleDay == null ? 'not set' : 'day ${profile.salaryCycleDay}'} · '
              'Language: English',
              style: GoogleFonts.dmSans(
                fontSize: AppTextSizes.small,
                height: 1.5,
                color: AppColors.muted,
              ),
            ),
          const SizedBox(height: 14),
          OutlinedButton(
            onPressed: _editProfile,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(46),
              side: const BorderSide(color: AppColors.fieldBorder),
              shape: RoundedRectangleBorder(borderRadius: AppRadii.card),
            ),
            child: Text(
              'Edit Profile',
              style: GoogleFonts.dmSans(
                fontWeight: FontWeight.w600,
                color: AppColors.primaryStrong,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _securitySection() {
    return _settingsLinkCard(
      icon: Icons.lock_outline_rounded,
      title: 'Security',
      description: 'Manage app lock, biometrics, password, and this login.',
      onTap: () => Navigator.of(context).pushNamed('/settings/security'),
    );
  }

  Widget _notificationsSection() {
    return _settingsLinkCard(
      icon: Icons.notifications_outlined,
      title: 'Notification settings',
      description: 'Choose which notifications appear in your tray.',
      onTap: () => Navigator.of(context).pushNamed('/notification-settings'),
    );
  }

  Widget _smsImportSection() {
    final supported = Theme.of(context).platform == TargetPlatform.android;
    return _settingsLinkCard(
      icon: Icons.sms_outlined,
      title: 'SMS transaction import',
      description: supported
          ? _smsImportEnabled == null
                ? 'Checking status…'
                : _smsImportEnabled!
                ? 'On · Automatic detection and transaction drafts.'
                : 'Off · Enable automatic detection or scan manually.'
          : 'Inbox sync requires Android · parser testing is available here.',
      onTap: () async {
        await Navigator.of(context).pushNamed('/sms-import-settings');
        if (mounted) await _loadSmsImportStatus();
      },
    );
  }

  Future<void> _changeAiConsent(bool allow) async {
    setState(() {
      _aiConsentSaving = true;
      _aiConsentError = null;
    });
    try {
      if (allow) {
        // Turning sharing on always shows the full disclosure first.
        if (!await requestAiConsent(context)) return;
      } else {
        await updateAiConsent(granted: false);
      }
      if (mounted) setState(() => _aiConsentGranted = allow);
    } catch (error) {
      if (!mounted) return;
      setState(
        () => _aiConsentError = error is ApiException
            ? error.message
            : 'Could not save your choice. Please try again.',
      );
    } finally {
      if (mounted) setState(() => _aiConsentSaving = false);
    }
  }

  Widget _aiConsentSection() {
    final granted = _aiConsentGranted;
    return FinCard(
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: Text(
                'AI data sharing',
                style: ink(AppTextSizes.bodyLarge, weight: FontWeight.w600),
              ),
              subtitle: Text(
                'Lets chat, receipt scanning, and AI insights send the data they need to $aiConsentProviders. Everything else works without it.',
                style: muted(AppTextSizes.small),
              ),
              value: granted ?? false,
              onChanged: granted == null || _aiConsentSaving
                  ? null
                  : _changeAiConsent,
            ),
            if (_aiConsentError != null) _inlineAlert(_aiConsentError!),
          ],
        ),
      ),
    );
  }

  Widget _aboutLegalSection() {
    return _settingsLinkCard(
      icon: Icons.info_outline_rounded,
      title: 'About & legal',
      description:
          'Learn about ${Branding.productName} and review Privacy and Terms.',
      onTap: () => Navigator.of(context).pushNamed('/about'),
    );
  }

  Widget _supportPrivacySection() {
    final supportEmail = ApiConfig.supportEmail.trim();
    return FinCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Support & privacy',
            style: ink(AppTextSizes.bodyLarge, weight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Text(
            'Report an app problem without attaching financial details, review our privacy policy, or permanently delete your account.',
            style: ink(AppTextSizes.small, color: AppColors.muted),
          ),
          const SizedBox(height: 14),
          if (supportEmail.isNotEmpty)
            OutlinedButton.icon(
              onPressed: () => launchUrlString(
                'mailto:$supportEmail?subject=${Uri.encodeComponent('${Branding.productName} app problem')}&body=${Uri.encodeComponent('Please describe what happened. Do not include account numbers, balances, transaction details, or passwords.\n\nApp version/device: ')}',
              ),
              icon: const Icon(Icons.support_agent_outlined),
              label: const Text('Report a problem'),
            ),
          TextButton.icon(
            onPressed: () => Navigator.of(context).pushNamed('/privacy'),
            icon: const Icon(Icons.privacy_tip_outlined),
            label: const Text('Privacy policy'),
          ),
          TextButton.icon(
            onPressed: () => Navigator.of(context).pushNamed('/delete-account'),
            style: TextButton.styleFrom(foregroundColor: AppColors.dangerInk),
            icon: const Icon(Icons.delete_outline_rounded),
            label: const Text('Delete account'),
          ),
        ],
      ),
    );
  }

  Widget _settingsLinkCard({
    required IconData icon,
    required String title,
    required String description,
    required VoidCallback onTap,
  }) {
    return Material(
      color: AppColors.card,
      borderRadius: AppRadii.card,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadii.card,
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: AppRadii.card,
            border: Border.all(color: AppColors.cardBorder),
            boxShadow: const [
              BoxShadow(
                color: AppColors.shadowMedium,
                blurRadius: 16,
                offset: Offset(0, 5),
              ),
            ],
          ),
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppColors.primarySoft,
                  borderRadius: AppRadii.control,
                ),
                child: Icon(icon, color: AppColors.primary, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: ink(AppTextSizes.body, weight: FontWeight.w600),
                    ),
                    const SizedBox(height: 3),
                    Text(description, style: muted(AppTextSizes.small)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const Icon(Icons.chevron_right_rounded, color: AppColors.muted),
            ],
          ),
        ),
      ),
    );
  }

  Widget _inlineAlert(String message) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.dangerSoft,
        borderRadius: AppRadii.control,
        border: Border.all(color: AppColors.danger.withValues(alpha: 0.18)),
      ),
      child: Text(
        message,
        style: textStyle(AppTextSizes.small, color: AppColors.dangerInk),
      ),
    );
  }
}
