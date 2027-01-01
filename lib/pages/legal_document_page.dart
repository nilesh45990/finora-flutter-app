import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher_string.dart';

import '../constants/branding.dart';
import '../theme/app_colors.dart';

class LegalDocumentPage extends StatelessWidget {
  final String title;
  final List<LegalSection> sections;
  final String lastUpdated;

  const LegalDocumentPage({
    super.key,
    required this.title,
    required this.sections,
    required this.lastUpdated,
  });

  factory LegalDocumentPage.privacy({Key? key}) => LegalDocumentPage(
    key: key,
    title: 'Privacy Policy',
    sections: _privacySections,
    lastUpdated: '31 December 2026',
  );

  factory LegalDocumentPage.terms({Key? key}) => LegalDocumentPage(
    key: key,
    title: 'Terms of Service',
    sections: _termsSections,
    lastUpdated: '1 January 2027',
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBackground,
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: AppColors.ink,
        elevation: 0,
        scrolledUnderElevation: 1,
        title: Text(
          title,
          style: GoogleFonts.dmSans(fontWeight: FontWeight.w600),
        ),
      ),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
          child: Center(
            child: Container(
              width: double.infinity,
              constraints: const BoxConstraints(maxWidth: 780),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: AppRadii.card,
                border: Border.all(color: AppColors.cardBorder),
              ),
              child: SelectionArea(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: textStyle(
                        AppTextSizes.display,
                        weight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      Branding.productName,
                      style: textStyle(
                        AppTextSizes.label,
                        weight: FontWeight.w600,
                        color: AppColors.primary,
                      ),
                    ),
                    const SizedBox(height: 24),
                    for (var index = 0; index < sections.length; index++) ...[
                      if (index > 0) const SizedBox(height: 24),
                      _Section(section: sections[index]),
                    ],
                    const SizedBox(height: 28),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppColors.primarySoft,
                        borderRadius: AppRadii.control,
                      ),
                      child: Text(
                        'Last updated: $lastUpdated',
                        style: textStyle(
                          AppTextSizes.small,
                          weight: FontWeight.w600,
                          color: AppColors.primaryStrong,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class LegalSection {
  final String heading;
  final List<LegalBlock> blocks;

  const LegalSection(this.heading, this.blocks);
}

sealed class LegalBlock {
  const LegalBlock();
}

class LegalParagraph extends LegalBlock {
  final String text;
  const LegalParagraph(this.text);
}

class LegalSubheading extends LegalBlock {
  final String text;
  const LegalSubheading(this.text);
}

class LegalBullets extends LegalBlock {
  final List<String> items;
  const LegalBullets(this.items);
}

class LegalEmail extends LegalBlock {
  final String before;
  final String email;
  final String after;
  const LegalEmail(this.before, this.email, this.after);
}

class _Section extends StatelessWidget {
  final LegalSection section;
  const _Section({required this.section});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          section.heading,
          style: textStyle(
            AppTextSizes.title,
            weight: FontWeight.w700,
            color: AppColors.ink,
          ),
        ),
        const SizedBox(height: 10),
        for (var index = 0; index < section.blocks.length; index++) ...[
          if (index > 0) const SizedBox(height: 10),
          _block(section.blocks[index]),
        ],
      ],
    );
  }

  Widget _block(LegalBlock block) {
    final bodyStyle = GoogleFonts.dmSans(
      fontSize: AppTextSizes.label,
      height: 1.65,
      color: AppColors.bodyText,
    );
    return switch (block) {
      LegalParagraph() => Text(block.text, style: bodyStyle),
      LegalSubheading() => Text(
        block.text,
        style: textStyle(
          AppTextSizes.body,
          weight: FontWeight.w700,
          color: AppColors.ink,
        ),
      ),
      LegalBullets() => Column(
        children: [
          for (final item in block.items)
            Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('•  ', style: bodyStyle),
                  Expanded(child: Text(item, style: bodyStyle)),
                ],
              ),
            ),
        ],
      ),
      LegalEmail() => Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(block.before, style: bodyStyle),
          InkWell(
            onTap: () => launchUrlString('mailto:${block.email}'),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(
                block.email,
                style: bodyStyle.copyWith(
                  color: AppColors.primary,
                  fontWeight: FontWeight.w600,
                  decoration: TextDecoration.underline,
                ),
              ),
            ),
          ),
          Text(block.after, style: bodyStyle),
        ],
      ),
    };
  }
}

const _privacySections = <LegalSection>[
  LegalSection('1. Introduction', [
    LegalParagraph(
      'This policy explains how ${Branding.productName} ("we", "our", or "us") collects, uses, shares, and safeguards information when you use our website, mobile app, and personal-finance services.',
    ),
  ]),
  LegalSection('2. Information We Collect', [
    LegalSubheading('2.1 Information you provide'),
    LegalBullets([
      'Account and profile information: Your name, email address, password-derived credentials, profile preferences, currency, timezone, and optional profile image URL.',
      'Financial records: Accounts, transactions, categories, budgets, goals, liabilities, recurring-payment instructions, notes, and related details that you add or confirm.',
      'Chat and receipt inputs: Transaction descriptions submitted to the Chat Agent and receipt or transaction images submitted for scanning. AI-generated results remain drafts until you review and confirm them.',
      'Support and communications: Information you provide when contacting us or responding to service communications.',
    ]),
    LegalSubheading('2.2 Payments and subscriptions'),
    LegalParagraph(
      'On Android and iOS, subscription checkout is provided by Google Play or Apple\'s App Store. Browser checkout is provided by our web payment processor. We receive and store identifiers and records needed to verify and manage a subscription, such as product, transaction, subscription, status, currency, and billing dates. We do not receive or store your complete card or bank-account credentials from checkout.',
    ),
    LegalSubheading('2.3 Information collected automatically'),
    LegalBullets([
      'Device, browser, operating-system, IP-address, and diagnostic information.',
      'Mobile app crash reports: The screen name, app version, device and operating-system details, a random app ID, and technical error details. We remove the text you enter, amounts, balances, and account details before sending an error report.',
      'Service timestamps, security events, feature usage, and AI-credit usage.',
      'Cookies or similar storage required for authentication and service operation.',
    ]),
  ]),
  LegalSection('3. How We Use Information', [
    LegalBullets([
      'Provide and secure your account and synchronize your confirmed financial records.',
      'Calculate balances, budgets, goal progress, debt activity, analytics, notifications, and insights.',
      'Parse Chat Agent requests and scan submitted images.',
      'Operate subscriptions, enforce plan limits, measure AI-credit usage, and maintain payment history.',
      'Send verification, password-recovery, security, and other administrative messages.',
      'Diagnose failures, prevent abuse, and improve reliability.',
      'Comply with legal obligations and enforce our Terms of Service.',
    ]),
  ]),
  LegalSection('4. AI Processing', [
    LegalParagraph(
      'AI features are optional and work only after you allow AI data sharing. Our AI providers are Groq and OpenAI. They receive the following so they can prepare a transaction draft, explanation, or brief:',
    ),
    LegalBullets([
      'Chat Agent: Your message and the names of your accounts, categories, payment methods, goals, and loans, with account types, goal targets and progress, loan balances, and regular payment amounts.',
      'Receipt scanning: The image you choose and the names of your accounts and categories.',
      'AI insights: Your insight summaries and their figures. With Premium, a weekly brief is prepared automatically while sharing is allowed.',
    ]),
    LegalParagraph(
      'We do not add your name, email address, or password to these requests, but your messages and images may contain personal details. You can turn AI data sharing off in Settings at any time, which stops future requests. AI output can be incomplete or incorrect, so the product asks you to review transaction drafts before saving them. We do not use your financial information for advertising.',
    ),
  ]),
  LegalSection('5. Sharing and Service Providers', [
    LegalParagraph(
      'We do not sell your personal information. We may share the minimum information needed with:',
    ),
    LegalBullets([
      'Cloud hosting, storage, database, monitoring, and email-delivery providers.',
      'Groq and OpenAI, when you have allowed AI data sharing, for chat, receipt scanning, and AI insights.',
      'Sentry, which receives crash reports from the mobile app so we can find and fix problems.',
      'Apple, Google Play, and our web payment processor when you start, restore, verify, or manage a subscription.',
      'Authorities or other parties when required by law or necessary to protect users, the service, or our rights.',
      'Other parties with your consent or at your direction.',
    ]),
  ]),
  LegalSection('6. Your Choices and Controls', [
    LegalBullets([
      'You can review and update financial records and profile preferences in the product.',
      'You can choose which categories of in-app financial notifications are enabled.',
      'You can manage an Android or iOS Premium subscription in the app store where it was purchased, or cancel browser billing from Plan & Payments.',
      'You can allow or turn off AI data sharing in Settings.',
      'You can permanently delete your account at any time in the mobile app from Settings > Delete account.',
      'You can request access, correction, or portability of personal data by contacting us.',
    ]),
    LegalEmail(
      'If you cannot use the app, email a privacy or account-deletion request to ',
      Branding.privacyEmail,
      ' from the address on your account. We may need to verify your identity before completing a request.',
    ),
  ]),
  LegalSection('7. Data Security and Retention', [
    LegalParagraph(
      'We use technical and organizational safeguards intended to protect information from unauthorized access, alteration, disclosure, or destruction. No transmission or storage system is completely secure. We retain information while your account is open.',
    ),
    LegalParagraph(
      'Deleting your account permanently removes your profile, financial records, AI drafts, notifications, and the plan and payment history stored by ${Branding.productName}. Security records that do not name you and backup copies may remain for a limited time. Apple, Google Play, and our web payment processor keep their own payment records under their own policies.',
    ),
    LegalParagraph(
      'Deleting your account does not cancel an App Store or Google Play subscription. Cancel it in the store where you bought it. A web subscription is cancelled automatically when you delete your account.',
    ),
  ]),
  LegalSection("8. Children's Privacy", [
    LegalParagraph(
      '${Branding.productName} is not directed to children under 13, and we do not knowingly collect personal information from children in this age group. Contact us if you believe a child has provided personal information so we can review and remove it where appropriate.',
    ),
  ]),
  LegalSection('9. Changes to This Policy', [
    LegalParagraph(
      'We may update this policy as the service changes. We will post the updated policy here, revise the date below, and provide additional notice when appropriate.',
    ),
  ]),
];

const _termsSections = <LegalSection>[
  LegalSection('1. Acceptance of Terms', [
    LegalParagraph(
      'By accessing or using ${Branding.productName}, you agree to these Terms of Service. If you do not agree, do not use the service.',
    ),
  ]),
  LegalSection('2. Description of Service', [
    LegalParagraph(
      '${Branding.productName} helps you organize accounts, transactions, categories, liabilities, budgets, recurring payments, goals, notifications, analytics, and financial insights. Some features use AI to prepare drafts, explanations, forecasts, or suggestions. Feature availability and usage limits depend on your current plan and supported device.',
    ),
  ]),
  LegalSection('3. Accounts and Security', [
    LegalBullets([
      'You must provide accurate registration information and keep it current.',
      'You are responsible for protecting your credentials and activity under your account.',
      'You must notify us promptly if you believe your account has been accessed without authorization.',
    ]),
  ]),
  LegalSection('4. Your Financial Data', [
    LegalParagraph(
      'You remain responsible for the records you add, import, edit, or confirm. Chat and receipt results are drafts and may be incomplete or incorrect. Review amounts, dates, accounts, categories, and other details before confirming them.',
    ),
  ]),
  LegalSection('5. Financial Information and Advice', [
    LegalParagraph(
      'The service is intended for organization and general informational support. It does not provide financial, investment, legal, accounting, or tax advice, and it does not guarantee any financial outcome. You are responsible for your decisions and for independently checking information that matters to those decisions.',
    ),
  ]),
  LegalSection('6. Plans, Billing, and Cancellation', [
    LegalBullets([
      'The current price, billing interval, included limits, and effective date are shown on the Pricing page before checkout.',
      'Premium is a recurring subscription processed by Google Play on Android, Apple\'s App Store on iOS, or our payment provider on the web.',
      'Android and iOS subscriptions are managed in the store where they were purchased. Browser subscriptions can be cancelled from Plan & Payments. Access continues until the expiry shown in your account unless the law or payment status requires otherwise.',
      'Changing plans changes feature access and usage limits. Existing records remain associated with your account, but creating additional items may be restricted when you are over a plan limit.',
      'Premium AI credits and other monthly allowances reset according to the billing cycle shown by the service. Free monthly AI credits reset each month, counted from your sign-up date. Unused monthly AI credits do not carry over.',
      'Free accounts with a verified email receive starter AI credits once per account. Starter credits do not expire and are used after your monthly credits.',
      'AI credits do not represent stored money and cannot be exchanged for cash.',
    ]),
  ]),
  LegalSection('7. Acceptable Use', [
    LegalParagraph('You agree not to:'),
    LegalBullets([
      'Use the service for unlawful, fraudulent, abusive, or harmful activity.',
      'Submit content you do not have the right to process.',
      'Attempt to bypass plan limits, security controls, or access restrictions.',
      'Interfere with the service or attempt unauthorized access to accounts, systems, or data.',
      'Use automated access in a way that degrades the service or violates these terms.',
    ]),
  ]),
  LegalSection('8. Intellectual Property', [
    LegalParagraph(
      'The service, including its software, design, text, graphics, logos, and other materials, is owned by us or our licensors and protected by applicable intellectual-property laws. These terms do not transfer ownership of your financial records to us.',
    ),
  ]),
  LegalSection('9. Suspension, Termination, and Account Requests', [
    LegalEmail(
      'We may suspend or terminate access when reasonably necessary to address a terms violation, security risk, legal requirement, or material harm to the service or its users. You can permanently delete your account from Settings > Delete account in the mobile app. This does not cancel an App Store or Google Play subscription, which you must cancel in that store. If you cannot use the app, contact ',
      Branding.privacyEmail,
      '. We may need to verify your identity before deleting the account.',
    ),
  ]),
  LegalSection('10. Service Availability and Liability', [
    LegalParagraph(
      'The service is provided on an "as is" and "as available" basis. To the maximum extent permitted by law, we are not liable for indirect, incidental, special, consequential, or punitive damages arising from use of the service. Nothing in these terms limits rights or liability that cannot legally be limited.',
    ),
  ]),
  LegalSection('11. Changes to These Terms', [
    LegalParagraph(
      'We may update these terms as the service changes. We will post the updated terms here, revise the date below, and provide additional notice when appropriate. Continued use after an update takes effect means you accept the revised terms.',
    ),
  ]),
];
