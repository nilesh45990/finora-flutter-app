/// Version of the disclosure below. The server accepts only its current
/// version, so change this together with AI_CONSENT_VERSION in finora-server
/// and finora-web whenever the data, the providers, or the purpose changes.
const int aiConsentVersion = 1;

const String aiConsentProviders = 'Groq and OpenAI';

const List<({String title, String detail})> aiConsentDataItems = [
  (
    title: 'Chat Agent',
    detail: 'Your message, plus the names of your accounts, categories, payment methods, goals, and loans, with goal targets and progress, loan balances, and regular loan payments.',
  ),
  (
    title: 'Receipt scanning',
    detail:
        'The image you choose, plus the names of your accounts and categories.',
  ),
  (
    title: 'AI insights and weekly brief',
    detail: 'Your insight summaries and their figures. With Premium, a brief is prepared automatically each week.',
  ),
];
