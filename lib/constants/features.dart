/// Android SMS import is held back from v1 because Google Play restricts SMS
/// permissions. To turn it on, also restore READ_SMS, RECEIVE_SMS,
/// POST_NOTIFICATIONS, and the FinancialSmsReceiver entry in
/// AndroidManifest.xml, plus the SMS wording in the privacy policy and terms.
const bool smsImportFeatureEnabled = false;
