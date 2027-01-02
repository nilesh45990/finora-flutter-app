import 'package:hisabniti_app/services/dashboard_api.dart';
import 'package:flutter_test/flutter_test.dart';

AccountOption account(String type, {int? defaultPaymentMethodId}) =>
    AccountOption(
      id: 1,
      name: 'Test account',
      type: type,
      balance: 0,
      isDefault: false,
      defaultPaymentMethodId: defaultPaymentMethodId,
    );

void main() {
  group('defaultPaymentMethodIdForAccount', () {
    test('uses the fixed payment method for constrained account types', () {
      expect(
        defaultPaymentMethodIdForAccount(
          account('cash', defaultPaymentMethodId: 3),
        ),
        5,
      );
      expect(
        defaultPaymentMethodIdForAccount(
          account('credit_card', defaultPaymentMethodId: 3),
        ),
        2,
      );
      expect(
        defaultPaymentMethodIdForAccount(
          account('wallet', defaultPaymentMethodId: 3),
        ),
        8,
      );
      expect(
        defaultPaymentMethodIdForAccount(
          account('investment', defaultPaymentMethodId: 3),
        ),
        4,
      );
    });

    test('uses a bank account configured default', () {
      expect(
        defaultPaymentMethodIdForAccount(
          account('bank', defaultPaymentMethodId: 6),
        ),
        6,
      );
    });

    test('parses the account default payment method from API data', () {
      final parsed = AccountOption.fromJson({
        'id': 12,
        'name': 'Salary account',
        'type': 'bank',
        'current_balance': 1000,
        'is_default': true,
        'default_payment_method_id': '3',
      });

      expect(parsed.defaultPaymentMethodId, 3);
      expect(defaultPaymentMethodIdForAccount(parsed), 3);
    });
  });
}
