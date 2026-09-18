import 'package:flutter/material.dart';

import '../services/categories_api.dart';
import '../widgets/category_editor.dart';

class CategoryEditPage extends StatelessWidget {
  final Category category;

  const CategoryEditPage({super.key, required this.category});

  @override
  Widget build(BuildContext context) => CategoryEditor(category: category);
}
