import '../constants/api.dart';
import 'auth_api.dart';

class Category {
  final int id;
  final int? userId;
  final String name;
  final String type;
  final String? icon;
  final String? colorCode;
  final int? parentCategoryId;
  final bool isSystem;

  const Category({
    required this.id,
    required this.name,
    required this.type,
    required this.isSystem,
    this.userId,
    this.icon,
    this.colorCode,
    this.parentCategoryId,
  });

  bool get isCustom => !isSystem && userId != null;

  factory Category.fromJson(Map<String, dynamic> json) => Category(
    id: _int(json['id']) ?? 0,
    userId: _int(json['user_id']),
    name: json['name']?.toString() ?? '',
    type: json['type']?.toString().toLowerCase() ?? 'expense',
    icon: json['icon']?.toString(),
    colorCode: json['color_code']?.toString(),
    parentCategoryId: _int(json['parent_category_id']),
    isSystem: json['is_system'] == true || json['is_system'] == 1,
  );
}

int? _int(dynamic value) =>
    value is num ? value.toInt() : int.tryParse(value?.toString() ?? '');

dynamic _unwrap(dynamic body) =>
    body is Map<String, dynamic> && body['data'] != null ? body['data'] : body;

List<dynamic> _list(dynamic value) {
  if (value is List) return value;
  if (value is Map<String, dynamic> && value['categories'] is List) {
    return value['categories'] as List;
  }
  return const [];
}

Category _categoryFromResponse(dynamic response) {
  final data = _unwrap(response);
  if (data is Map<String, dynamic>) return Category.fromJson(data);
  throw ApiException('Invalid category response', 200);
}

Future<List<Category>> getCategories({String? type}) async {
  final query = type == null ? '' : '?type=${Uri.encodeQueryComponent(type)}';
  final response = await apiGet('${ApiConfig.apiBase}/api/v1/categories$query');
  return _list(_unwrap(response))
      .whereType<Map<String, dynamic>>()
      .map(Category.fromJson)
      .where((category) => category.id > 0 && category.name.trim().isNotEmpty)
      .toList();
}

Future<Category> createCategory({
  required String name,
  required String icon,
  required String colorCode,
}) async => _categoryFromResponse(
  await apiPost('${ApiConfig.apiBase}/api/v1/categories', {
    'name': name,
    'type': 'expense',
    'icon': icon,
    'color_code': colorCode,
  }),
);

Future<Category> updateCategory(
  int id, {
  required String name,
  required String icon,
  required String colorCode,
}) async => _categoryFromResponse(
  await apiPatch('${ApiConfig.apiBase}/api/v1/categories/$id', {
    'name': name,
    'type': 'expense',
    'icon': icon,
    'color_code': colorCode,
  }),
);
