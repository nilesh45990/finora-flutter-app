import 'package:flutter/material.dart';

import '../constants/ai_consent.dart';
import '../constants/branding.dart';
import '../services/ai_consent_api.dart';
import '../services/auth_api.dart';
import '../theme/app_colors.dart';

const _declinedException = ApiException(
  'AI data sharing is off, so nothing was sent to an AI provider. You can keep using everything else, or allow it in Settings.',
  403,
  code: aiConsentRequiredCode,
);

/// Runs an AI [request]. When the server reports that the user has not allowed
/// AI data sharing, asks for permission and repeats the request if they agree.
Future<T> withAiConsent<T>(
  BuildContext context,
  Future<T> Function() request,
) async {
  try {
    return await request();
  } on ApiException catch (error) {
    if (error.code != aiConsentRequiredCode) rethrow;
    if (!context.mounted) rethrow;
    if (!await requestAiConsent(context)) throw _declinedException;
    return request();
  }
}

/// Shows the disclosure and returns true once the server has saved permission.
Future<bool> requestAiConsent(BuildContext context) async {
  final allowed = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => const _AiConsentSheet(),
  );
  return allowed ?? false;
}

class _AiConsentSheet extends StatefulWidget {
  const _AiConsentSheet();

  @override
  State<_AiConsentSheet> createState() => _AiConsentSheetState();
}

class _AiConsentSheetState extends State<_AiConsentSheet> {
  bool _saving = false;
  String? _error;

  Future<void> _allow() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await updateAiConsent(granted: true);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error is ApiException
            ? error.message
            : 'Could not save your choice. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Allow AI data sharing?',
              style: ink(AppTextSizes.title, weight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Text(
              '${Branding.productName} uses $aiConsentProviders, which are outside companies, to turn your words and receipts into draft transactions and to explain your insights. When you use an AI feature, we send them:',
              style: muted(AppTextSizes.body),
            ),
            const SizedBox(height: 14),
            for (final item in aiConsentDataItems)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      style: ink(AppTextSizes.body, weight: FontWeight.w600),
                    ),
                    const SizedBox(height: 2),
                    Text(item.detail, style: muted(AppTextSizes.small)),
                  ],
                ),
              ),
            Text(
              'We do not add your name, email address, or password. Messages and images may still contain personal details, so check them first.',
              style: muted(AppTextSizes.small),
            ),
            const SizedBox(height: 8),
            Text(
              'This is optional. Everything else works without it, and you can turn it off in Settings at any time.',
              style: muted(AppTextSizes.small),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: _saving
                    ? null
                    : () => Navigator.of(context).pushNamed('/privacy'),
                child: const Text('Read the Privacy Policy'),
              ),
            ),
            if (_error != null) ...[
              Text(
                _error!,
                style: textStyle(
                  AppTextSizes.small,
                  weight: FontWeight.w600,
                  color: AppColors.dangerInk,
                ),
              ),
              const SizedBox(height: 8),
            ],
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _saving
                        ? null
                        : () => Navigator.pop(context, false),
                    child: const Text('Not now'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: _saving ? null : _allow,
                    child: Text(_saving ? 'Saving…' : 'Allow'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
