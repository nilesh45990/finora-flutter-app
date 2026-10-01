import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../services/auth_api.dart';
import '../services/notifications_api.dart';
import '../services/message_sync_api.dart';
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
  bool _messageSyncing = false;
  bool _automaticSyncEnabled = false;
  bool _automaticSyncLoading = true;
  String? _messageSyncStatus;

  @override
  void initState() {
    super.initState();
    _loadUser();
    _loadProfile();
    _loadPreferences();
    _loadAutomaticMessageSync();
  }

  Future<void> _loadAutomaticMessageSync() async {
    if (defaultTargetPlatform != TargetPlatform.android) {
      setState(() => _automaticSyncLoading = false);
      return;
    }
    try {
      final enabled = await getAutomaticMessageSyncEnabled();
      if (enabled) await requestMessageSyncNotificationPermission();
      if (mounted) setState(() => _automaticSyncEnabled = enabled);
    } catch (_) {
      if (mounted) {
        setState(
          () =>
              _messageSyncStatus = 'Could not read the automatic sync setting.',
        );
      }
    } finally {
      if (mounted) setState(() => _automaticSyncLoading = false);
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
        () => _preferencesError = err is ApiException && err.message.isNotEmpty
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
        _preferencesError = err is ApiException && err.message.isNotEmpty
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
          const SizedBox(height: 16),
          _messageSyncSection(),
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
            Text('Loading preferences…', style: muted(12))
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
    return FinCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Security', style: ink(15, weight: FontWeight.w600)),
          const SizedBox(height: 8),
          Text(
            'Password last changed 3 months ago.',
            style: GoogleFonts.dmSans(
              fontSize: 12,
              height: 1.5,
              color: AppColors.muted,
            ),
          ),
          const SizedBox(height: 14),
          OutlinedButton(
            onPressed: () =>
                Navigator.of(context).pushNamed('/change-password'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(46),
              side: const BorderSide(color: AppColors.fieldBorder),
              shape: RoundedRectangleBorder(borderRadius: AppRadii.card),
            ),
            child: Text(
              'Change Password',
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

  Widget _notificationsSection() {
    return FinCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Notifications', style: ink(15, weight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text(
            'Choose which financial events appear in your notification inbox.',
            style: GoogleFonts.dmSans(
              fontSize: 12,
              height: 1.5,
              color: AppColors.muted,
            ),
          ),
          const SizedBox(height: 12),
          if (_preferencesLoading)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'Loading notification preferences…',
                style: muted(12),
              ),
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

  Widget _messageSyncSection() {
    final supported = Theme.of(context).platform == TargetPlatform.android;
    return FinCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Message sync', style: ink(15, weight: FontWeight.w600)),
          const SizedBox(height: 6),
          Text(
            supported
                ? 'Find posted bank and payment transactions in the last 7 days. Personal messages, OTPs, failed payments, and promotions are filtered on this device.'
                : 'Automatic financial-message sync is currently available on Android only.',
            style: GoogleFonts.dmSans(
              fontSize: 12,
              height: 1.5,
              color: AppColors.muted,
            ),
          ),
          if (supported) ...[
            const SizedBox(height: 12),
            Container(
              decoration: BoxDecoration(
                color: const Color(0xFFFBFCFE),
                borderRadius: AppRadii.card,
                border: Border.all(color: AppColors.line),
              ),
              child: SwitchListTile(
                value: _automaticSyncEnabled,
                onChanged: _automaticSyncLoading || _messageSyncing
                    ? null
                    : _setAutomaticMessageSync,
                title: Text(
                  'Automatically sync new financial SMS',
                  style: ink(13, weight: FontWeight.w600),
                ),
                subtitle: Text(
                  _automaticSyncEnabled
                      ? 'New matching SMS is queued automatically; a periodic catch-up checks for anything missed.'
                      : 'Off — messages are scanned only when you use the manual sync button.',
                  style: muted(12),
                ),
                activeThumbColor: Colors.white,
                activeTrackColor: AppColors.primary,
              ),
            ),
          ],
          if (_messageSyncStatus != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.06),
                borderRadius: AppRadii.control,
              ),
              child: Text(_messageSyncStatus!, style: muted(12)),
            ),
          ],
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: !supported || _messageSyncing
                ? null
                : _confirmAndSyncMessages,
            icon: _messageSyncing
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.sms_outlined),
            label: Text(
              _messageSyncing ? 'Syncing…' : 'Sync financial messages',
            ),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: () =>
                Navigator.of(context).pushNamed('/message-imports'),
            child: const Text('Review extracted transactions'),
          ),
        ],
      ),
    );
  }

  Future<void> _setAutomaticMessageSync(bool enabled) async {
    if (enabled) {
      final allowed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Enable automatic message sync?'),
          content: const Text(
            'Finora will monitor newly received SMS and periodically check the last 7 days for messages that look like posted financial transactions. Matching messages are sent to Finora for extraction, but no transaction is added until you confirm it.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Enable'),
            ),
          ],
        ),
      );
      if (allowed != true || !mounted) return;
    }
    setState(() {
      _automaticSyncLoading = true;
      _messageSyncStatus = null;
    });
    try {
      await setAutomaticMessageSyncEnabled(enabled);
      if (enabled) await requestMessageSyncNotificationPermission();
      if (!mounted) return;
      setState(() {
        _automaticSyncEnabled = enabled;
        _messageSyncStatus = enabled
            ? 'Automatic sync enabled. New financial messages will appear in Review extracted transactions.'
            : 'Automatic message sync disabled.';
      });
    } on PlatformException catch (error) {
      if (mounted) {
        setState(
          () => _messageSyncStatus =
              error.message ?? 'Message access was not granted.',
        );
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _messageSyncStatus = error is ApiException
              ? error.message
              : 'Could not update automatic message sync.',
        );
      }
    } finally {
      if (mounted) setState(() => _automaticSyncLoading = false);
    }
  }

  Future<void> _confirmAndSyncMessages() async {
    final allowed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Allow financial message import?'),
        content: const Text(
          'Finora will scan the last 7 days of SMS on this device. Only messages that look like posted financial transactions are sent for extraction. Nothing is added to your transactions until you review and confirm it.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    if (allowed != true || !mounted) return;
    setState(() {
      _messageSyncing = true;
      _messageSyncStatus = null;
    });
    try {
      final summary = await syncFinancialMessages();
      if (!mounted) return;
      setState(
        () => _messageSyncStatus = summary.scanned == 0
            ? 'No posted financial messages were found.'
            : 'Scanned ${summary.scanned}: ${summary.drafted} ready to review, ${summary.needsReview} unresolved, ${summary.duplicate} already synced, ${summary.ignored} ignored.',
      );
    } on PlatformException catch (error) {
      if (mounted) {
        setState(
          () => _messageSyncStatus =
              error.message ?? 'Message access was not granted.',
        );
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _messageSyncStatus = error is ApiException
              ? error.message
              : 'Could not sync messages.',
        );
      }
    } finally {
      if (mounted) setState(() => _messageSyncing = false);
    }
  }

  Widget _preferenceRow(String type, String label, bool enabled, bool saving) {
    final savingThis = saving;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFFBFCFE),
        borderRadius: AppRadii.card,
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
                  style: muted(12),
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
