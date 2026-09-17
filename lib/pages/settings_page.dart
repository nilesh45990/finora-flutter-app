import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../services/auth_api.dart';
import '../services/notifications_api.dart';
import '../services/profile_api.dart';
import '../theme/app_colors.dart';
import '../widgets/app_shell.dart';
import '../widgets/dashboard_widgets.dart';

/// Port of finora-web/src/pages/Settings.tsx (+ Settings.css).
///
/// Sections: Profile, Security, and Notifications. Notification toggles
/// mirror the web notification-preferences-grid, but laid out as a single
/// column of rows like the rest of the mobile app.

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

  NotificationPreferences? _preferences;
  String? _preferencesError;
  bool _preferencesLoading = true;
  String? _preferenceSaving;

  @override
  void initState() {
    super.initState();
    _loadUser();
    _loadProfile();
    _loadPreferences();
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

  Future<void> _loadPreferences() async {
    setState(() {
      _preferencesLoading = true;
      _preferencesError = null;
    });
    try {
      final preferences = await getNotificationPreferences();
      if (!mounted) return;
      setState(() => _preferences = preferences);
    } catch (err) {
      if (!mounted) return;
      setState(
        () => _preferencesError =
            err is ApiException && err.message.isNotEmpty
            ? err.message
            : 'Failed to load notification preferences',
      );
    } finally {
      if (mounted) setState(() => _preferencesLoading = false);
    }
  }

  Future<void> _togglePreference(String type, bool enabled) async {
    final previous = _preferences;
    if (previous == null || _preferenceSaving != null) return;

    setState(() {
      _preferenceSaving = type;
      _preferencesError = null;
      _preferences = NotificationPreferences(
        categories: {...previous.categories, type: enabled},
      );
    });
    try {
      final updated = await updateNotificationPreferences({type: enabled});
      if (!mounted) return;
      setState(() => _preferences = updated);
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _preferences = previous;
        _preferencesError =
            err is ApiException && err.message.isNotEmpty
            ? err.message
            : 'Failed to save notification preference';
      });
    } finally {
      if (mounted) setState(() => _preferenceSaving = null);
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
      sub: 'Manage your profile, security, and preferences',
      selectedId: 'settings',
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          _profileSection(),
          const SizedBox(height: 16),
          _securitySection(),
          const SizedBox(height: 16),
          _notificationsSection(),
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
                  style: GoogleFonts.inter(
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
            Text('Loading preferences…', style: muted(12))
          else if (_profileError != null)
            _inlineAlert(_profileError!)
          else if (profile != null)
            Text(
              'Currency: ${profile.currencyCode.isEmpty ? 'INR' : profile.currencyCode} · '
              'Timezone: ${profile.timezone.isEmpty ? 'Asia/Kolkata' : profile.timezone} · '
              'Language: English',
              style: GoogleFonts.inter(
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
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            child: Text(
              'Edit Profile',
              style: GoogleFonts.inter(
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
    return FinCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Security', style: ink(15, weight: FontWeight.w600)),
          const SizedBox(height: 8),
          Text(
            'Password last changed 3 months ago.',
            style: GoogleFonts.inter(
              fontSize: 12,
              height: 1.5,
              color: AppColors.muted,
            ),
          ),
          const SizedBox(height: 14),
          OutlinedButton(
            onPressed: () => Navigator.of(context).pushNamed('/change-password'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(46),
              side: const BorderSide(color: AppColors.fieldBorder),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            child: Text(
              'Change Password',
              style: GoogleFonts.inter(
                fontWeight: FontWeight.w600,
                color: AppColors.primaryStrong,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _notificationsSection() {
    return FinCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Notifications', style: ink(15, weight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text(
            'Choose which financial events appear in your notification inbox.',
            style: GoogleFonts.inter(
              fontSize: 12,
              height: 1.5,
              color: AppColors.muted,
            ),
          ),
          const SizedBox(height: 12),
          if (_preferencesLoading)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text('Loading notification preferences…', style: muted(12)),
            )
          else if (_preferencesError != null)
            _inlineAlert(_preferencesError!)
          else if (_preferences != null)
            Column(
              children: [
                for (final type in notificationTypes)
                  _preferenceRow(
                    type,
                    notificationLabels[type] ?? type,
                    _preferences!.categories[type] ?? false,
                    _preferenceSaving == type,
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _preferenceRow(String type, String label, bool enabled, bool saving) {
    final savingThis = saving;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFFBFCFE),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.line),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: ink(13, weight: FontWeight.w600)),
                const SizedBox(height: 3),
                Text(
                  savingThis
                      ? 'Saving…'
                      : enabled
                      ? 'Enabled'
                      : 'Disabled',
                  style: muted(11),
                ),
              ],
            ),
          ),
          Switch(
            value: enabled,
            activeThumbColor: Colors.white,
            activeTrackColor: AppColors.primary,
            inactiveThumbColor: AppColors.muted,
            inactiveTrackColor: AppColors.line,
            onChanged: _preferenceSaving != null
                ? null
                : (value) => _togglePreference(type, value),
          ),
        ],
      ),
    );
  }

  Widget _inlineAlert(String message) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.dangerSoft,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.danger.withValues(alpha: 0.18)),
      ),
      child: Text(
        message,
        style: GoogleFonts.inter(fontSize: 12, color: AppColors.danger),
      ),
    );
  }
}
