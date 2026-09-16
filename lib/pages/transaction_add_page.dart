import 'package:flutter/material.dart';

import '../widgets/transaction_editor.dart';

class TransactionAddPage extends StatelessWidget {
  const TransactionAddPage({super.key});

  @override
  Widget build(BuildContext context) {
    final type = ModalRoute.of(context)?.settings.arguments;
    return TransactionEditor(initialType: type is String ? type : 'expense');
  }
}
