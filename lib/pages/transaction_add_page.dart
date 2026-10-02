import 'package:flutter/material.dart';

import '../widgets/transaction_editor.dart';

class TransactionAddPage extends StatelessWidget {
  const TransactionAddPage({super.key});

  @override
  Widget build(BuildContext context) {
    final arguments = ModalRoute.of(context)?.settings.arguments;
    final type = arguments is Map
        ? arguments['type']?.toString()
        : arguments?.toString();
    return TransactionEditor(
      initialType: type ?? 'expense',
      initialDestinationType: arguments is Map
          ? arguments['destinationType']?.toString()
          : null,
      initialDestinationId: arguments is Map
          ? int.tryParse('${arguments['destinationId'] ?? ''}')
          : null,
      initialAmount: arguments is Map
          ? double.tryParse('${arguments['amount'] ?? ''}')
          : null,
      initialCategoryId: arguments is Map
          ? int.tryParse('${arguments['categoryId'] ?? ''}')
          : null,
      initialAccountId: arguments is Map
          ? int.tryParse('${arguments['accountId'] ?? ''}')
          : null,
      initialPaymentMethodId: arguments is Map
          ? int.tryParse('${arguments['paymentMethodId'] ?? ''}')
          : null,
      initialNote: arguments is Map ? arguments['note']?.toString() : null,
      initialDescription: arguments is Map
          ? arguments['description']?.toString()
          : null,
      initialDate: arguments is Map
          ? DateTime.tryParse('${arguments['date'] ?? ''}')
          : null,
      recurringTemplateId: arguments is Map
          ? int.tryParse('${arguments['recurringTemplateId'] ?? ''}')
          : null,
      recurringDueDate: arguments is Map
          ? arguments['recurringDueDate']?.toString()
          : null,
      initialRecurring: arguments is Map && arguments['recurring'] == true,
    );
  }
}
