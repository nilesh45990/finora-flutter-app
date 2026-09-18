import 'package:flutter/material.dart';

import '../services/liabilities_api.dart';
import '../widgets/liability_editor.dart';

class LiabilityEditPage extends StatelessWidget {
  final Liability liability;

  const LiabilityEditPage({super.key, required this.liability});

  @override
  Widget build(BuildContext context) => LiabilityEditor(liability: liability);
}
