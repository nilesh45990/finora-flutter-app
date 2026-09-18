import 'package:flutter/material.dart';

import '../services/goals_api.dart';
import '../widgets/goal_editor.dart';

class GoalEditPage extends StatelessWidget {
  final Goal goal;

  const GoalEditPage({super.key, required this.goal});

  @override
  Widget build(BuildContext context) => GoalEditor(goal: goal);
}
