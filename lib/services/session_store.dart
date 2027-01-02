import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../utils/unique_id.dart';

const String guestUserIdKey = 'hisabniti.guestUserId';
const String authUserIdKey = 'hisabniti.authUserId';
const FlutterSecureStorage _sessionStorage = FlutterSecureStorage();

final _numericOwner = RegExp(r'^\d+$');
final _guestOwner = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
);

/// True when [owner] is a cloud account id or a persisted guest UUID.
bool isVaultOwner(String owner) =>
    _numericOwner.hasMatch(owner) || _guestOwner.hasMatch(owner);

bool isGuestOwner(String owner) => _guestOwner.hasMatch(owner);

Future<String?> getGuestUserId() async {
  final value = (await _sessionStorage.read(key: guestUserIdKey))?.trim();
  return value == null || value.isEmpty ? null : value;
}

Future<String> ensureGuestUserId() async {
  final existing = await getGuestUserId();
  if (existing != null) return existing;
  final guestUserId = createUniqueId();
  await _sessionStorage.write(key: guestUserIdKey, value: guestUserId);
  return guestUserId;
}

Future<void> clearGuestUserId() => _sessionStorage.delete(key: guestUserIdKey);

Future<String?> getAuthUserId() async {
  final value = (await _sessionStorage.read(key: authUserIdKey))?.trim();
  return value == null || value.isEmpty ? null : value;
}

Future<void> saveAuthUserId(String authUserId) =>
    _sessionStorage.write(key: authUserIdKey, value: authUserId);

Future<void> clearAuthUserId() => _sessionStorage.delete(key: authUserIdKey);
