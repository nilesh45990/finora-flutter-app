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
      initialRecurring: arguments is Map && arguments['recurring'] == true,
    );
  }
}
