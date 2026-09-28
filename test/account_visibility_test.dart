import 'package:finora_app/services/accounts_api.dart';
import 'package:finora_app/services/chat_transactions_api.dart';
import 'package:finora_app/services/dashboard_api.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('account visibility', () {
    test('summary rows exclude system and global accounts', () {
      expect(_summaryRow({'is_system': true}).isVisible, isFalse);
      expect(_summaryRow({'is_system': 1}).isVisible, isFalse);
      expect(_summaryRow({'is_global': 'true'}).isVisible, isFalse);
      expect(_summaryRow({'source_type': 'global'}).isVisible, isFalse);
      expect(_summaryRow({'source': 'system'}).isVisible, isFalse);
    });

    test('summary rows keep user accounts visible', () {
      expect(_summaryRow({'is_system': false}).isVisible, isTrue);
      expect(_summaryRow({'source_type': 'manual'}).isVisible, isTrue);
    });

    test('account options exclude system and global choices', () {
      expect(_accountOption({'is_system': '1'}).isSelectable, isFalse);
      expect(_accountOption({'is_global': true}).isSelectable, isFalse);
      expect(_accountOption({'source_type': 'system'}).isSelectable, isFalse);
      expect(_accountOption({'source': 'global'}).isSelectable, isFalse);
      expect(_accountOption({'source_type': 'manual'}).isSelectable, isTrue);
    });

    test('chat account options use the same visibility rules', () {
      final options = ChatQuickOptions.fromJson({
        'accounts': [
          {'id': 1, 'name': 'Global', 'is_global': true},
          {'id': 2, 'name': 'System', 'source_type': 'system'},
          {'id': 3, 'name': 'Personal', 'source_type': 'manual'},
        ],
      });

      expect(options.accounts.map((account) => account.name), ['Personal']);
    });
  });
}

AccountSummaryRow _summaryRow(Map<String, dynamic> values) =>
    AccountSummaryRow.fromJson({
      'id': 1,
      'name': 'Account',
      'type': 'bank',
      ...values,
    });

AccountOption _accountOption(Map<String, dynamic> values) =>
    AccountOption.fromJson({
      'id': 1,
      'name': 'Account',
      'type': 'bank',
      ...values,
    });
