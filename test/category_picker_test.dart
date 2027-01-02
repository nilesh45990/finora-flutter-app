import 'package:hisabniti_app/widgets/category_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'category picker groups children without repeating parent names',
    (tester) async {
      String? selected = '';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AppCategoryPickerField(
              value: selected,
              includeAll: true,
              categories: const [
                AppCategoryOption(
                  id: '1',
                  name: 'Groceries',
                  group: 'Food & Dining',
                  type: 'expense',
                  icon: Icons.shopping_cart_outlined,
                ),
                AppCategoryOption(
                  id: '2',
                  name: 'Restaurants',
                  group: 'Food & Dining',
                  type: 'expense',
                  icon: Icons.restaurant_outlined,
                ),
              ],
              onChanged: (value) => selected = value,
            ),
          ),
        ),
      );

      await tester.tap(find.text('All categories'));
      await tester.pumpAndSettle();

      expect(find.text('FOOD & DINING'), findsOneWidget);
      expect(find.text('Groceries'), findsOneWidget);
      expect(find.text('Restaurants'), findsOneWidget);
      expect(find.text('Food & Dining · Groceries'), findsNothing);

      await tester.tap(find.text('Groceries'));
      await tester.pumpAndSettle();
      expect(selected, '1');
    },
  );
}
