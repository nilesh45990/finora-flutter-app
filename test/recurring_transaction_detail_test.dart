import 'package:hisabniti_app/services/dashboard_api.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('transaction detail reads its recurring schedule', () {
    final transaction = TransactionDetail.fromJson({
      'id': 151,
      'amount': 20000,
      'type': 'expense',
      'account': 'Bank',
      'category': 'Investments',
      'note': 'Monthly SIP',
      'date': 1791802200000,
      'created_at': '',
      'updated_at': '',
      'is_recurring': true,
      'recurring_template_id': 42,
      'recurring_template': {
        'recurring_frequency_id': 3,
        'interval_count': 3,
        'start_date': '2026-10-12',
        'end_date': '2027-10-12',
        'create_mode': 'REMINDER',
        'reminder_enabled': true,
      },
    });

    expect(transaction.isRecurring, isTrue);
    expect(transaction.recurringTemplate, isNotNull);
    expect(transaction.recurringTemplate!.recurringFrequencyId, 3);
    expect(transaction.recurringTemplate!.intervalCount, 3);
    expect(transaction.recurringTemplate!.startDate, '2026-10-12');
    expect(transaction.recurringTemplate!.endDate, '2027-10-12');
    expect(transaction.recurringTemplate!.createMode, 'REMINDER');
    expect(transaction.recurringTemplate!.reminderEnabled, isTrue);
  });
}
