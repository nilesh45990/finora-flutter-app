import '../constants/api.dart';
import '../offline/offline_store.dart';
import '../utils/coercion.dart';
import '../utils/number_parsers.dart';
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
  final bool isSelectable;
  final int sortOrder;

  const Category({
    required this.id,
    required this.name,
    required this.type,
    required this.isSystem,
    this.userId,
    this.icon,
    this.colorCode,
    this.parentCategoryId,
    this.isSelectable = true,
    this.sortOrder = 100,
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
    isSelectable:
        json['is_selectable'] == null ||
        json['is_selectable'] == true ||
        json['is_selectable'] == 1,
    sortOrder: _int(json['sort_order']) ?? 100,
  );
}

int? _int(dynamic value) => parseOptionalInt(value);

dynamic _unwrap(dynamic body) => unwrapApiData(body);

List<dynamic> _list(dynamic value) =>
    coerceList(value, collectionKeys: const ['categories']);

Category _categoryFromResponse(dynamic response) {
  final data = _unwrap(response);
  if (data is Map<String, dynamic>) return Category.fromJson(data);
  throw ApiException('Invalid category response', 200);
}

Future<List<Category>> getCategories({String? type}) async {
  if (await offlineStore.initialized) {
    return (await offlineStore.rows('categories'))
        .where((row) => type == null || row['type'] == type)
        .map(Category.fromJson)
        .toList();
  }
  final query = type == null ? '' : '?type=${Uri.encodeQueryComponent(type)}';
  final response = await apiGetCached(
    '${ApiConfig.apiBase}/api/v1/categories$query',
  );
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
}) async {
  if (await offlineStore.initialized) {
    return Category.fromJson(
      await offlineStore.mutate('categories', 'create', {
        'name': name,
        'type': 'expense',
        'icon': icon,
        'color_code': colorCode,
      }),
    );
  }
  final category = _categoryFromResponse(
    await apiPost('${ApiConfig.apiBase}/api/v1/categories', {
      'name': name,
      'type': 'expense',
      'icon': icon,
      'color_code': colorCode,
    }),
  );
  invalidateApiGetCache('${ApiConfig.apiBase}/api/v1/categories');
  return category;
}

Future<Category> updateCategory(
  int id, {
  required String name,
  required String icon,
  required String colorCode,
}) async {
  if (await offlineStore.initialized) {
    return Category.fromJson(
      await offlineStore.mutate('categories', 'update', {
        'name': name,
        'type': 'expense',
        'icon': icon,
        'color_code': colorCode,
      }, id: id),
    );
  }
  final category = _categoryFromResponse(
    await apiPatch('${ApiConfig.apiBase}/api/v1/categories/$id', {
      'name': name,
      'type': 'expense',
      'icon': icon,
      'color_code': colorCode,
    }),
  );
  invalidateApiGetCache('${ApiConfig.apiBase}/api/v1/categories');
  return category;
}
