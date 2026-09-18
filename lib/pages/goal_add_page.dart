import 'package:flutter/material.dart';

import '../widgets/goal_editor.dart';

class GoalAddPage extends StatelessWidget {
  const GoalAddPage({super.key});

  @override
  Widget build(BuildContext context) {
    final arguments = ModalRoute.of(context)?.settings.arguments;
    final presetId = arguments is Map
        ? arguments['presetId']?.toString()
        : null;
    return GoalEditor(presetId: presetId);
  }
}
