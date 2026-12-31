import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../services/auth_api.dart';
import '../services/message_sync_api.dart';
import '../theme/app_colors.dart';
import '../utils/navigation.dart';
import '../widgets/dashboard_widgets.dart';
import '../constants/branding.dart';

class SmsImportSettingsPage extends StatefulWidget {
  const SmsImportSettingsPage({super.key});

  @override
  State<SmsImportSettingsPage> createState() => _SmsImportSettingsPageState();
}

class _SmsImportSettingsPageState extends State<SmsImportSettingsPage> {
  final _developerSenderController = TextEditingController(text: 'HDFCBK');
  final _developerBodyController = TextEditingController(
    text: 'Rs. 1,450.00 debited from HDFC Bank A/C XX4921 on 12-OCT-2026 to SWIGGY. Ref No 6281920192. Avail Bal: Rs. 42,300.50',
  );
  MessageSyncStatus _syncStatus = MessageSyncStatus.unsupported;
  bool _loading = true;
  bool _updating = false;
  bool _syncing = false;
  bool _testingSms = false;
  int _pendingDrafts = 0;
  String? _message;
  bool _messageIsError = false;
  String? _developerMessage;
  bool _developerMessageIsError = false;

  bool get _supported => defaultTargetPlatform == TargetPlatform.android;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    if (mounted) setState(() => _loading = true);
    try {
      final status = await getMessageSyncStatus();
      var pendingDrafts = _pendingDrafts;
      try {
        final imports = await getMessageImports();
        pendingDrafts = imports.items
            .where(
              (item) =>
                  item.status == 'drafted' || item.status == 'needs_review',
            )
            .length;
      } catch (_) {
        // Device settings remain usable when the draft count is unavailable.
      }
      if (!mounted) return;
      setState(() {
        _syncStatus = status;
        _pendingDrafts = pendingDrafts;
      });
    } catch (error) {
      if (!mounted) return;
      _setMessage(
        error is ApiException && error.message.isNotEmpty
            ? error.message
            : 'Could not load SMS import settings.',
        error: true,
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _setAutomaticImport(bool enabled) async {
    if (enabled) {
      final allowed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Enable automatic SMS import?'),
          content: const Text(
            '${Branding.productName} will read incoming SMS and periodically scan the last 7 days for completed money transactions. Matching messages are securely sent for extraction and remain drafts until you review and confirm them. OTPs, failed payments, reminders, and promotions are filtered out.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Not now'),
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
      _updating = true;
      _message = null;
    });
    try {
      if (enabled) {
        final notificationsAllowed =
            await requestMessageSyncNotificationPermission();
        if (!notificationsAllowed) {
          _setMessage(
            'Allow ${Branding.productName} notifications so you can be alerted when transaction drafts are ready.',
            error: true,
          );
          return;
        }
      }
      await setAutomaticMessageSyncEnabled(enabled);
      if (!mounted) return;
      _setMessage(
        enabled
            ? 'Automatic SMS import is on. New matching transactions will be prepared as drafts.'
            : 'Automatic SMS import is off.',
      );
      await _refresh();
    } on PlatformException catch (error) {
      if (!mounted) return;
      _setMessage(error.message ?? 'SMS access was not granted.', error: true);
    } catch (error) {
      if (!mounted) return;
      _setMessage(
        error is ApiException ? error.message : 'Could not update SMS import.',
        error: true,
      );
    } finally {
      if (mounted) setState(() => _updating = false);
    }
  }

  Future<void> _syncNow() async {
    final allowed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Scan recent financial SMS?'),
        content: const Text(
          '${Branding.productName} will scan the last 7 days. Only messages that look like completed financial transactions are sent for extraction, and every result remains a draft until you confirm it.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Scan now'),
          ),
        ],
      ),
    );
    if (allowed != true || !mounted) return;

    setState(() {
      _syncing = true;
      _message = null;
    });
    try {
      final summary = await syncFinancialMessages();
      if (!mounted) return;
      _setMessage(
        summary.scanned == 0
            ? 'No completed financial transactions were found.'
            : 'Scanned ${summary.scanned} messages: ${summary.drafted + summary.needsReview} ready to review, ${summary.duplicate} already imported, and ${summary.ignored} ignored.',
      );
      await _refresh();
    } on PlatformException catch (error) {
      if (!mounted) return;
      _setMessage(error.message ?? 'SMS access was not granted.', error: true);
    } catch (error) {
      if (!mounted) return;
      _setMessage(
        error is ApiException ? error.message : 'Could not sync messages.',
        error: true,
      );
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  void _setMessage(String message, {bool error = false}) {
    if (!mounted) return;
    setState(() {
      _message = message;
      _messageIsError = error;
    });
  }

  Future<void> _submitDeveloperSms() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final sender = _developerSenderController.text.trim();
    final body = _developerBodyController.text.trim();
    if (sender.isEmpty || body.isEmpty) {
      setState(() {
        _developerMessage = 'Enter both an SMS sender and message body.';
        _developerMessageIsError = true;
      });
      return;
    }

    setState(() {
      _testingSms = true;
      _developerMessage = null;
    });
    DeveloperSmsSyncResult? result;
    try {
      final submitted = await submitDeveloperSms(sender: sender, body: body);
      result = submitted;
      if (!mounted) return;
      final reason = submitted.reason?.trim();
      final message = switch (submitted.status) {
        'drafted' => 'Test SMS parsed successfully and a draft was created.',
        'needs_review' => 'Test SMS reached the parser but needs manual account or transaction details.',
        'ignored' =>
          'Test SMS was ignored${reason == null || reason.isEmpty ? '.' : ': $reason'}',
        'duplicate' => 'This test SMS was already imported. Change the message and try again.',
        _ => 'Test SMS completed with status: ${submitted.status}.',
      };
      setState(() {
        _developerMessage = message;
        _developerMessageIsError = !submitted.readyForReview;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _developerMessage = _developerSubmissionError(error);
        _developerMessageIsError = true;
      });
    } finally {
      if (mounted) setState(() => _testingSms = false);
    }
    if (result != null && mounted) {
      try {
        await _refresh();
      } catch (_) {
        // A successful parser result remains visible even if status refresh fails.
      }
    }
  }

  String _developerSubmissionError(Object error) {
    if (error is ApiException && error.message.isNotEmpty) {
      return error.message;
    }
    final detail = error.toString().replaceFirst(RegExp(r'^Exception:\s*'), '');
    return detail.isEmpty
        ? 'Could not submit the test SMS.'
        : 'Could not submit the test SMS: $detail';
  }

  Future<void> _reviewDrafts() async {
    await Navigator.of(context).pushNamed('/message-imports');
    if (mounted) await _refresh();
  }

  @override
  void dispose() {
    _developerSenderController.dispose();
    _developerBodyController.dispose();
    super.dispose();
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
          'SMS Transaction Import',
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
          onRefresh: _refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _statusCard(),
                      if (_message != null) ...[
                        const SizedBox(height: 14),
                        _messageCard(),
                      ],
                      const SizedBox(height: 20),
                      _sectionLabel('AUTOMATIC IMPORT'),
                      const SizedBox(height: 10),
                      _automaticImportCard(),
                      const SizedBox(height: 20),
                      _sectionLabel('SYNC & REVIEW'),
                      const SizedBox(height: 10),
                      _syncAndReviewCard(),
                      if (kDebugMode || !_supported) ...[
                        const SizedBox(height: 20),
                        _sectionLabel('DEVELOPER TOOLS'),
                        const SizedBox(height: 10),
                        _developerSmsCard(),
                      ],
                      const SizedBox(height: 20),
                      _privacyCard(),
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

  Widget _statusCard() {
    final enabled = _syncStatus.enabled;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: enabled
              ? const [AppColors.balanceGradientStart, AppColors.primaryStrong]
              : const [Color(0xFF52677A), Color(0xFF354A5D)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: AppRadii.card,
        boxShadow: const [
          BoxShadow(
            color: AppColors.shadowStrong,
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
            child: Icon(
              enabled ? Icons.sms_rounded : Icons.sms_outlined,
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
                  !_supported
                      ? 'Browser parser testing'
                      : _loading
                      ? 'Checking SMS import…'
                      : enabled
                      ? 'Automatic import is on'
                      : 'Automatic import is off',
                  style: textStyle(
                    AppTextSizes.bodyLarge,
                    weight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  !_supported
                      ? 'Inbox access requires Android, but you can paste an SMS below to test the complete import pipeline.'
                      : enabled
                      ? 'Financial SMS will be prepared as drafts for your review.'
                      : 'You can still run a manual scan whenever you choose.',
                  style: GoogleFonts.dmSans(
                    fontSize: AppTextSizes.small,
                    height: 1.4,
                    color: Colors.white.withValues(alpha: .8),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _automaticImportCard() {
    return FinCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          SwitchListTile(
            contentPadding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
            secondary: const Icon(
              Icons.autorenew_rounded,
              color: AppColors.primary,
            ),
            title: Text(
              'Automatically import financial SMS',
              style: ink(AppTextSizes.label, weight: FontWeight.w600),
            ),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                _supported
                    ? 'Monitor new messages and run a periodic catch-up for anything missed.'
                    : 'This setting is available on Android only.',
                style: muted(AppTextSizes.caption),
              ),
            ),
            value: _supported && _syncStatus.enabled,
            activeThumbColor: Colors.white,
            activeTrackColor: AppColors.primary,
            inactiveThumbColor: AppColors.muted,
            inactiveTrackColor: AppColors.line,
            onChanged: !_supported || _loading || _updating
                ? null
                : _setAutomaticImport,
          ),
          const Divider(indent: 16, endIndent: 16),
          _permissionRow(
            Icons.mark_chat_read_outlined,
            'SMS access',
            _syncStatus.smsPermissionGranted,
          ),
          const Divider(indent: 56, endIndent: 16),
          _permissionRow(
            Icons.notifications_active_outlined,
            'Review notifications',
            _syncStatus.notificationPermissionGranted,
          ),
        ],
      ),
    );
  }

  Widget _permissionRow(IconData icon, String label, bool granted) {
    return ListTile(
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      leading: Icon(icon, color: AppColors.muted, size: 20),
      title: Text(
        label,
        style: ink(AppTextSizes.small, weight: FontWeight.w600),
      ),
      trailing: Text(
        granted ? 'Allowed' : 'Not allowed',
        style: textStyle(
          AppTextSizes.caption,
          weight: FontWeight.w600,
          color: granted ? AppColors.successInk : AppColors.muted,
        ),
      ),
    );
  }

  Widget _syncAndReviewCard() {
    final lastSync = _syncStatus.lastSyncedAt;
    return FinCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.history_rounded, color: AppColors.muted),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Last successful scan',
                      style: muted(AppTextSizes.caption),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      lastSync == null
                          ? 'No scans yet'
                          : DateFormat('d MMM yyyy, h:mm a')
                                .format(lastSync.toLocal()),
                      style: ink(AppTextSizes.label, weight: FontWeight.w600),
                    ),
                    if (lastSync != null)
                      Text(
                        '${_syncStatus.lastScanned} checked · ${_syncStatus.lastReviewCount} new for review',
                        style: muted(AppTextSizes.caption),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: !_supported || _syncing ? null : _syncNow,
            icon: _syncing
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.sync_rounded),
            label: Text(_syncing ? 'Scanning…' : 'Scan SMS now'),
          ),
          const SizedBox(height: 9),
          OutlinedButton.icon(
            onPressed: _reviewDrafts,
            icon: const Icon(Icons.fact_check_outlined),
            label: Text(
              _pendingDrafts == 0
                  ? 'Review extracted transactions'
                  : 'Review extracted transactions ($_pendingDrafts)',
            ),
          ),
        ],
      ),
    );
  }

  Widget _privacyCard() {
    return FinCard(
      showShadow: false,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.shield_outlined, color: AppColors.success, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'You stay in control',
                  style: ink(AppTextSizes.label, weight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                Text(
                  '${Branding.productName} filters OTPs, failed payments, reminders, and promotions. Detected transactions remain drafts and never enter your records until you confirm them.',
                  style: muted(AppTextSizes.caption),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _developerSmsCard() {
    return FinCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.developer_mode_rounded,
                color: AppColors.primary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Test SMS pipeline',
                      style: ink(AppTextSizes.label, weight: FontWeight.w600),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Inject a message into the real backend parser without Android SMS permissions. The result remains a review draft.',
                      style: muted(AppTextSizes.caption),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _developerSenderController,
            enabled: !_testingSms,
            maxLength: 80,
            decoration: const InputDecoration(
              labelText: 'SMS sender',
              hintText: 'HDFCBK',
              counterText: '',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _developerBodyController,
            enabled: !_testingSms,
            minLines: 4,
            maxLines: 8,
            maxLength: 1000,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) {
              if (!_testingSms) _submitDeveloperSms();
            },
            decoration: const InputDecoration(
              labelText: 'SMS message',
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _testingSms ? null : _submitDeveloperSms,
            icon: _testingSms
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.send_rounded),
            label: Text(_testingSms ? 'Testing pipeline…' : 'Submit test SMS'),
          ),
          if (_developerMessage != null) ...[
            const SizedBox(height: 12),
            _inlineDeveloperMessage(),
          ],
        ],
      ),
    );
  }

  Widget _inlineDeveloperMessage() {
    final color = _developerMessageIsError
        ? AppColors.danger
        : AppColors.successInk;
    final background = _developerMessageIsError
        ? AppColors.dangerSoft
        : AppColors.successSoft;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: background,
        borderRadius: AppRadii.control,
        border: Border.all(color: color.withValues(alpha: .18)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            _developerMessageIsError
                ? Icons.error_outline_rounded
                : Icons.check_circle_outline_rounded,
            color: color,
            size: 18,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              _developerMessage!,
              style: textStyle(AppTextSizes.small, color: color),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionLabel(String label) => Text(
    label,
    style: GoogleFonts.dmSans(
      fontSize: AppTextSizes.caption,
      fontWeight: FontWeight.w600,
      letterSpacing: 1.1,
      color: AppColors.muted,
    ),
  );

  Widget _messageCard() {
    final color = _messageIsError ? AppColors.dangerInk : AppColors.primary;
    final background = _messageIsError
        ? AppColors.dangerSoft
        : AppColors.primarySoft;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: background,
        borderRadius: AppRadii.control,
        border: Border.all(color: color.withValues(alpha: .18)),
      ),
      child: Row(
        children: [
          Icon(
            _messageIsError
                ? Icons.error_outline_rounded
                : Icons.info_outline_rounded,
            color: color,
            size: 18,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              _message!,
              style: textStyle(AppTextSizes.small, color: color),
            ),
          ),
        ],
      ),
    );
  }
}
