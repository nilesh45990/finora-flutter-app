import 'package:flutter_test/flutter_test.dart';

import 'package:finora_app/main.dart';

void main() {
  testWidgets('Login page shows web copy', (WidgetTester tester) async {
    await tester.pumpWidget(const FinoraApp());

    expect(find.text('Your money is waiting.'), findsOneWidget);
    expect(find.text('Log in to Finora'), findsOneWidget);
    expect(find.text('Come back to clarity, not clutter.'), findsOneWidget);
  });
}
