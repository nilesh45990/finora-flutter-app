import 'package:hisabniti_app/pages/change_password_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('shows the form and enables submit for valid passwords', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: ChangePasswordPage()));

    final scrollView = find.byType(SingleChildScrollView);
    expect(scrollView, findsOneWidget);
    expect(tester.getSize(scrollView).height, greaterThan(0));
    expect(find.byType(TextField), findsNWidgets(3));

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'OldPassword1');
    await tester.enterText(fields.at(1), 'NewPassword2');
    await tester.enterText(fields.at(2), 'NewPassword2');
    await tester.pump();

    final submit = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(submit.onPressed, isNotNull);
  });
}
