import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../services/auth_api.dart';
import '../services/message_sync_api.dart';
import '../services/profile_api.dart';
import '../theme/app_colors.dart';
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

  @override
  void initState() {
    super.initState();
    _loadUser();
    _loadProfile();
    _loadSmsImportStatus();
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
      setState(() => _profile = profile);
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
          const SizedBox(height: 16),
          _securitySection(),
          const SizedBox(height: 16),
          _notificationsSection(),
          const SizedBox(height: 16),
          _smsImportSection(),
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
          Text('Profile', style: ink(15, weight: FontWeight.w600)),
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
                  style: GoogleFonts.dmSans(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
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
                      style: ink(15, weight: FontWeight.w700),
                    ),
                    if ((user?.email.isNotEmpty == true))
                      Text(
                        user!.email,
                        overflow: TextOverflow.ellipsis,
                        style: muted(12),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (_profileLoading)
            Text('Loading profile…', style: muted(12))
          else if (_profileError != null)
            _inlineAlert(_profileError!)
          else if (profile != null)
            Text(
              'Currency: ${profile.currencyCode.isEmpty ? 'INR' : profile.currencyCode} · '
              'Timezone: ${profile.timezone.isEmpty ? 'Asia/Kolkata' : profile.timezone} · '
              'Language: English',
              style: GoogleFonts.dmSans(
                fontSize: 12,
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
      description: 'Update your password and keep your account secure.',
      onTap: () => Navigator.of(context).pushNamed('/change-password'),
    );
  }

  Widget _notificationsSection() {
    return _settingsLinkCard(
      icon: Icons.notifications_outlined,
      title: 'Notification settings',
      description: 'Choose the financial alerts you want to receive.',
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

  Widget _aboutLegalSection() {
    return _settingsLinkCard(
      icon: Icons.info_outline_rounded,
      title: 'About & legal',
      description: 'Learn about Finora and review Privacy and Terms.',
      onTap: () => Navigator.of(context).pushNamed('/about'),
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
                color: Color(0x14102A43),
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
                    Text(title, style: ink(14, weight: FontWeight.w700)),
                    const SizedBox(height: 3),
                    Text(description, style: muted(12)),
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
        style: GoogleFonts.dmSans(fontSize: 12, color: AppColors.danger),
      ),
    );
  }
}
