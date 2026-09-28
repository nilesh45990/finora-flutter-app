import 'package:flutter/material.dart';

import '../widgets/liability_editor.dart';

class LiabilityAddPage extends StatelessWidget {
  const LiabilityAddPage({super.key});

  @override
  Widget build(BuildContext context) {
    final arguments = ModalRoute.of(context)?.settings.arguments;
    final presetId = arguments is Map
        ? arguments['presetId']?.toString()
        : null;
    return LiabilityEditor(presetId: presetId);
  }
}
