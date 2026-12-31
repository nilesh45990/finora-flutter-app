import '../constants/ai_consent.dart';
import '../constants/api.dart';
import 'auth_api.dart';

const String aiConsentRequiredCode = 'AI_CONSENT_REQUIRED';

/// Saves the user's AI data-sharing choice on the server, which enforces it.
Future<void> updateAiConsent({required bool granted}) async {
  await apiPatch('${ApiConfig.apiBase}/api/v1/users/me/ai-consent', {
    'granted': granted,
    if (granted) 'version': aiConsentVersion,
  });
}
