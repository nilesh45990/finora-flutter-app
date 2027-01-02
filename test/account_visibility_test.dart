import 'package:hisabniti_app/services/accounts_api.dart';
import 'package:hisabniti_app/services/chat_transactions_api.dart';
import 'package:hisabniti_app/services/dashboard_api.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('user-owned accounts', () {
    test('summary rows are visible and editable', () {
      final row = _summaryRow();
      expect(row.isVisible, isTrue);
      expect(row.canEdit, isTrue);
    });

    test('account options are selectable', () {
      expect(_accountOption().isSelectable, isTrue);
    });

    test('chat options keep every returned user account', () {
      final options = ChatQuickOptions.fromJson({
        'accounts': [
          {'id': 1, 'name': 'Cash', 'type': 'cash'},
          {'id': 2, 'name': 'Bank', 'type': 'bank'},
        ],
      });

      expect(options.accounts.map((account) => account.name), ['Cash', 'Bank']);
    });
  });
}

AccountSummaryRow _summaryRow() =>
    AccountSummaryRow.fromJson({'id': 1, 'name': 'Account', 'type': 'bank'});

AccountOption _accountOption() =>
    AccountOption.fromJson({'id': 1, 'name': 'Account', 'type': 'bank'});
