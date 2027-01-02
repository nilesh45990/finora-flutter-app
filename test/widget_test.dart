import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';

import 'package:hisabniti_app/constants/branding.dart';
import 'package:hisabniti_app/pages/login_page.dart';
import 'package:hisabniti_app/pages/legal_document_page.dart';
import 'package:hisabniti_app/pages/signup_page.dart';
import 'package:hisabniti_app/theme/app_theme.dart';

void main() {
  testWidgets('Login page shows focused auth controls', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light(), home: const LoginPage()),
    );

    expect(find.text('SECURE ACCOUNT ACCESS'), findsOneWidget);
    expect(find.text('Welcome back.'), findsOneWidget);
    expect(find.text('Log in to ${Branding.productName}'), findsOneWidget);
    expect(find.text('EMAIL ADDRESS'), findsOneWidget);
    expect(find.text('PASSWORD'), findsOneWidget);
    expect(find.text('Your money is waiting.'), findsNothing);
    expect(find.text('Come back to clarity, not clutter.'), findsNothing);
  });

  testWidgets('Signup page uses the focused account form', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light(), home: const SignupPage()),
    );

    expect(find.text('CREATE YOUR ACCOUNT'), findsOneWidget);
    expect(find.text('Let’s get you started.'), findsOneWidget);
    expect(find.text('YOUR NAME'), findsOneWidget);
    expect(find.text('EMAIL ADDRESS'), findsOneWidget);
    expect(find.text('CREATE A PASSWORD'), findsOneWidget);
    expect(find.text('Make your money feel manageable.'), findsNothing);
  });

  testWidgets('Signup lets users review legal documents before consent', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const SignupPage(),
        routes: {
          '/terms': (_) => LegalDocumentPage.terms(),
          '/privacy': (_) => LegalDocumentPage.privacy(),
        },
      ),
    );

    await tester.ensureVisible(find.text('Terms of Service'));
    await tester.tap(find.text('Terms of Service'));
    await tester.pumpAndSettle();

    expect(find.text('1. Acceptance of Terms'), findsOneWidget);
    expect(find.text('Last updated: 1 October 2026'), findsOneWidget);
  });
}
