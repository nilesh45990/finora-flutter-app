import 'package:flutter/material.dart';

import '../services/dashboard_api.dart';
import '../widgets/transaction_editor.dart';

class TransactionEditPage extends StatelessWidget {
  final TransactionDetail txn;

  const TransactionEditPage({super.key, required this.txn});

  @override
  Widget build(BuildContext context) => TransactionEditor(transaction: txn);
}
