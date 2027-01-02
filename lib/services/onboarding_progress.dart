import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

const _stageKey = 'hisabniti.onboarding.stage';
const _draftKey = 'hisabniti.onboarding.accountDraft';
const _setupChecklistDismissedKey = 'hisabniti.dashboard.setupChecklist.dismissed';

class OnboardingAccountDraft {
  final String name;
  final String type;
  final String balance;

  const OnboardingAccountDraft({
    this.name = 'Main account',
    this.type = 'bank',
    this.balance = '',
  });

  Map<String, dynamic> toJson() => {
    'name': name,
    'type': type,
    'balance': balance,
  };

  factory OnboardingAccountDraft.fromJson(Map<String, dynamic> json) =>
      OnboardingAccountDraft(
        name: json['name']?.toString() ?? 'Main account',
        type: json['type']?.toString() ?? 'bank',
        balance: json['balance']?.toString() ?? '',
      );
}

Future<String?> getOnboardingStage() async {
  final prefs = await SharedPreferences.getInstance();
  return prefs.getString(_stageKey);
}

Future<bool> hasPendingOnboarding() async =>
    (await getOnboardingStage()) != null;

Future<void> saveOnboardingStage(String stage) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(_stageKey, stage);
}

Future<OnboardingAccountDraft> loadOnboardingAccountDraft() async {
  final prefs = await SharedPreferences.getInstance();
  final raw = prefs.getString(_draftKey);
  if (raw == null || raw.isEmpty) return const OnboardingAccountDraft();
  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map) {
      return OnboardingAccountDraft.fromJson(
        Map<String, dynamic>.from(decoded),
      );
    }
  } catch (_) {}
  return const OnboardingAccountDraft();
}

Future<void> saveOnboardingAccountDraft(OnboardingAccountDraft draft) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(_draftKey, jsonEncode(draft.toJson()));
}

Future<void> completeOnboarding() async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.remove(_stageKey);
  await prefs.remove(_draftKey);
}

Future<bool> isSetupChecklistDismissed() async =>
    (await SharedPreferences.getInstance()).getBool(
      _setupChecklistDismissedKey,
    ) ??
    false;

Future<void> dismissSetupChecklist() async {
  await (await SharedPreferences.getInstance()).setBool(
    _setupChecklistDismissedKey,
    true,
  );
}
