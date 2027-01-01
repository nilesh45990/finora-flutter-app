import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/api.dart';
import '../offline/offline_store.dart';
import '../offline/offline_sync.dart';
import '../constants/features.dart';
import '../main.dart' show navigatorKey;
import '../utils/unique_id.dart';
import 'onboarding_progress.dart';

const String _tokenKey = 'finora.token';
const String _refreshTokenKey = 'finora.refreshToken';
const String _userKey = 'finora.user';
const String _pendingVerificationEmailKey = 'finora.pendingVerificationEmail';
const String _installationIdKey = 'finora.installationId';
const FlutterSecureStorage _credentialStorage = FlutterSecureStorage();
const MethodChannel _messageSyncChannel = MethodChannel(
  'com.hisabniti.app/message_sync',
);
Future<void>? _credentialMigration;

const Duration _requestTimeout = Duration(seconds: 30);

/// For AI generation, receipt scans and file exports. Longer than the server's
/// own 60-second AI limit so its error message can still reach the user.
const Duration slowRequestTimeout = Duration(seconds: 90);

/// How long a request waits for a token refresh before reporting an error.
const Duration _refreshWaitTimeout = Duration(seconds: 20);

/// Keeps the splash screen short; the refresh continues in the background.
const Duration _startupRefreshWaitTimeout = Duration(seconds: 8);
const Duration _refreshRequestTimeout = Duration(seconds: 60);
const int _unauthorizedStatus = 401;
const int _serverErrorStatus = 500;
const int _networkErrorStatus = 0;
const String _networkErrorCode = 'NETWORK_ERROR';
const String _timeoutErrorCode = 'REQUEST_TIMEOUT';
const String _connectionMessage =
    "You're offline or the connection is slow. Please try again.";
const String _serverUnavailableMessage =
    'The server is temporarily unavailable. Please try again.';
const String _uncertainWriteMessage =
    'The connection was lost before we got a reply. Check whether your change was saved before trying again.';

class _CachedGet {
  final Future<dynamic> response;
  final DateTime expiresAt;

  const _CachedGet({required this.response, required this.expiresAt});
}

final Map<String, _CachedGet> _getCache = {};

/// Mirrors `ApiError` in finora-web/src/api/auth.ts.
class ApiException implements Exception {
  final String message;
  final int status;
  final String? code;
  final Map<String, dynamic>? details;

  const ApiException(this.message, this.status, {this.code, this.details});

  @override
  String toString() => message;
}

class ApiDownload {
  final Uint8List bytes;
  final String? contentType;

  const ApiDownload({required this.bytes, required this.contentType});
}

/// Centralized 401 handler: clears stored auth and redirects to /login.
/// Uses [navigatorKey] so it works without a BuildContext.
Future<void> handleUnauthorized() async {
  // A server session can expire while the local vault remains available.
  if (offlineStore.ready) return;
  await clearAuth();
  final navigator = navigatorKey.currentState;
  if (navigator != null) {
    navigator.pushNamedAndRemoveUntil('/login', (_) => false);
  }
}

/// True only when the session has really ended. Network failures, rate limits
/// and server errors are temporary and must never sign the user out.
bool _isSessionEnded(Object error) =>
    error is ApiException && error.status == _unauthorizedStatus;

/// Applies a timeout and turns connection failures into a readable error.
/// [isWrite] marks requests that may have been saved despite a lost reply.
Future<http.Response> _withConnectionHandling(
  Future<http.Response> request, {
  Duration timeout = _requestTimeout,
  bool isWrite = false,
}) async {
  final message = isWrite ? _uncertainWriteMessage : _connectionMessage;
  try {
    return await request.timeout(timeout);
  } on TimeoutException {
    throw ApiException(message, _networkErrorStatus, code: _timeoutErrorCode);
  } on http.ClientException {
    throw ApiException(message, _networkErrorStatus, code: _networkErrorCode);
  }
}

String _loginUrl() => '${ApiConfig.apiBase}/api/v1/auth/login';

Future<String> _getInstallationId() async {
  final prefs = await SharedPreferences.getInstance();
  final existing = prefs.getString(_installationIdKey)?.trim();
  if (existing != null && existing.isNotEmpty) return existing;

  final installationId = createUniqueId();
  await prefs.setString(_installationIdKey, installationId);
  return installationId;
}

String _devicePlatform() {
  if (kIsWeb) return 'web';
  return switch (defaultTargetPlatform) {
    TargetPlatform.android => 'android',
    TargetPlatform.iOS => 'ios',
    _ => 'web',
  };
}

/// Mirrors `derivePasswordSHA256` in web: SHA-256(saltBytes + utf8(password)),
/// hex-encoded. Salt is base64; empty salt means SHA-256(password) only.
String derivePasswordSha256(String password, String saltBase64) {
  final passwordBytes = utf8.encode(password);
  List<int> data = passwordBytes;
  if (saltBase64.isNotEmpty) {
    try {
      final saltBytes = base64.decode(saltBase64.trim());
      data = [...saltBytes, ...passwordBytes];
    } on FormatException {
      data = passwordBytes;
    }
  } else {
    data = passwordBytes;
  }
  return sha256.convert(data).toString();
}

/// Whether a user is signed in on this device. Services that must stop at
/// sign-out, such as the purchase listener, follow this value.
final ValueNotifier<bool> signedIn = ValueNotifier(false);

Future<void> setToken(
  String token, [
  Map<String, dynamic>? user,
  String? refreshToken,
]) async {
  await _ensureCredentialMigration();
  final prefs = await SharedPreferences.getInstance();
  await _credentialStorage.write(key: _tokenKey, value: token);
  if (refreshToken != null && refreshToken.isNotEmpty) {
    await _credentialStorage.write(key: _refreshTokenKey, value: refreshToken);
  }
  if (user != null) {
    await prefs.setString(_userKey, jsonEncode(user));
  }
  signedIn.value = true;
  if (!smsImportFeatureEnabled) return;
  try {
    final storedUser = await getStoredUser();
    final ownerId = _messageSyncOwnerId(storedUser, token);
    if (ownerId != null) {
      await _messageSyncChannel.invokeMethod<bool>(
        'resumeAutomaticMessageSync',
        {'api_base': ApiConfig.apiBase, 'token': token, 'owner_id': ownerId},
      );
    }
  } on MissingPluginException {
    // Non-Android builds do not register the native message-sync channel.
  } on PlatformException {
    // Authentication should still succeed if native sync cannot resume.
  }
}

/// Mirrors `updateStoredUserProfile()` in web: merges the given fields into
/// the cached user without replacing the token.
Future<void> updateStoredUserProfile(Map<String, dynamic> updates) async {
  final prefs = await SharedPreferences.getInstance();
  final raw = prefs.getString(_userKey);
  Map<String, dynamic> merged;
  if (raw == null || raw.isEmpty) {
    merged = {};
  } else {
    final decoded = jsonDecode(raw);
    merged = decoded is Map<String, dynamic> ? decoded : {};
  }
  merged.addAll(updates);
  await prefs.setString(_userKey, jsonEncode(merged));
}

Future<void> setPendingVerificationEmail(String email) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(_pendingVerificationEmailKey, email);
}

Future<String> getPendingVerificationEmail() async {
  final prefs = await SharedPreferences.getInstance();
  return prefs.getString(_pendingVerificationEmailKey) ?? '';
}

Future<void> clearPendingVerificationEmail() async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.remove(_pendingVerificationEmailKey);
}

Future<String?> getToken() async {
  await _ensureCredentialMigration();
  return _credentialStorage.read(key: _tokenKey);
}

Future<String?> _getRefreshToken() async {
  await _ensureCredentialMigration();
  return _credentialStorage.read(key: _refreshTokenKey);
}

Future<void> _ensureCredentialMigration() =>
    _credentialMigration ??= _migrateLegacyCredentials();

Future<void> _migrateLegacyCredentials() async {
  final prefs = await SharedPreferences.getInstance();
  final legacyToken = prefs.getString(_tokenKey);
  final legacyRefreshToken = prefs.getString(_refreshTokenKey);
  final secureToken = await _credentialStorage.read(key: _tokenKey);
  final secureRefreshToken = await _credentialStorage.read(
    key: _refreshTokenKey,
  );

  if ((secureToken == null || secureToken.isEmpty) &&
      legacyToken != null &&
      legacyToken.isNotEmpty) {
    await _credentialStorage.write(key: _tokenKey, value: legacyToken);
  }
  if ((secureRefreshToken == null || secureRefreshToken.isEmpty) &&
      legacyRefreshToken != null &&
      legacyRefreshToken.isNotEmpty) {
    await _credentialStorage.write(
      key: _refreshTokenKey,
      value: legacyRefreshToken,
    );
  }

  // Delete the plaintext values only after every required secure write succeeded.
  await prefs.remove(_tokenKey);
  await prefs.remove(_refreshTokenKey);
}

Future<Map<String, dynamic>?> getStoredUser() async {
  final prefs = await SharedPreferences.getInstance();
  final raw = prefs.getString(_userKey);
  if (raw == null || raw.isEmpty) return null;
  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map<String, dynamic>) return decoded;
  } catch (_) {}
  return null;
}

Future<void> clearAuth() async {
  await offlineStore.close();
  signedIn.value = false;
  _getCache.clear();
  try {
    if (smsImportFeatureEnabled) {
      await _messageSyncChannel.invokeMethod<void>('pauseAutomaticMessageSync');
    }
  } on MissingPluginException {
    // Non-Android builds do not register the native message-sync channel.
  } on PlatformException {
    // Signing out must still clear local authentication if native sync fails.
  }
  final prefs = await SharedPreferences.getInstance();
  await _ensureCredentialMigration();
  await _credentialStorage.delete(key: _tokenKey);
  await _credentialStorage.delete(key: _refreshTokenKey);
  // Clean up legacy values as well in case sign-out follows an interrupted migration.
  await prefs.remove(_tokenKey);
  await prefs.remove(_refreshTokenKey);
  await prefs.remove(_userKey);
  await completeOnboarding();
}

String? _messageSyncOwnerId(Map<String, dynamic>? user, String token) {
  for (final key in const ['id', 'user_id', 'userId', 'email']) {
    final value = user?[key]?.toString().trim();
    if (value != null && value.isNotEmpty) return value;
  }
  final claims = _parseJwt(token);
  for (final key in const ['sub', 'user_id', 'userId', 'email']) {
    final value = claims?[key]?.toString().trim();
    if (value != null && value.isNotEmpty) return value;
  }
  return null;
}

Future<void> logout() async {
  final refreshToken = await _getRefreshToken();
  try {
    if (refreshToken != null && refreshToken.isNotEmpty) {
      await http
          .post(
            Uri.parse('${ApiConfig.apiBase}/api/v1/auth/logout'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'refreshToken': refreshToken}),
          )
          .timeout(const Duration(seconds: 5));
    }
  } catch (_) {
    // Local sign-out must still complete when the API is unavailable.
  } finally {
    await clearAuth();
  }
}

Map<String, dynamic>? _parseJwt(String? token) {
  if (token == null || token.isEmpty) return null;
  try {
    final parts = token.split('.');
    if (parts.length < 2) return null;
    var payload = parts[1].replaceAll('-', '+').replaceAll('_', '/');
    while (payload.length % 4 != 0) {
      payload += '=';
    }
    final json = utf8.decode(base64.decode(payload));
    final decoded = jsonDecode(json);
    if (decoded is Map<String, dynamic>) return decoded;
  } catch (_) {}
  return null;
}

/// Mirrors `isAuthenticated()` in web: true when a token exists and, if it
/// carries an `exp` claim, it has not expired yet. An expired session is kept
/// when the refresh fails for a temporary reason, so pages can offer a retry.
Future<bool> isAuthenticated() async {
  final token = await getToken();
  final user = await getStoredUser();
  final owner = (user?['id'] ?? user?['user_id'])?.toString();
  if (token != null && token.isNotEmpty && owner != null) {
    try {
      await offlineStore.open(owner);
      if (await offlineStore.initialized) return true;
    } catch (error) {
      offlineSyncStatus.value = 'Could not open the local vault: $error';
    }
  }
  if (token == null || token.isEmpty) {
    if ((await _getRefreshToken())?.isEmpty ?? true) return false;
    return _refreshAuthentication();
  }
  final payload = _parseJwt(token);
  if (payload == null) return true;
  final exp = payload['exp'];
  if (exp is num) {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    if (exp.toInt() > now) return true;
    return _refreshAuthentication();
  }
  return true;
}

Future<bool> _refreshAuthentication() async {
  try {
    await refreshToken(waitTimeout: _startupRefreshWaitTimeout);
    return true;
  } catch (error) {
    if (!_isSessionEnded(error)) return true;
    await clearAuth();
    return false;
  }
}

String _stringField(Map<String, dynamic>? source, List<String> keys) {
  if (source == null) return '';
  for (final key in keys) {
    final value = source[key];
    if (value is String && value.trim().isNotEmpty) return value.trim();
  }
  return '';
}

/// Mirrors `getCurrentUserProfile()` in web: display name, email, initials.
Future<UserProfile> getCurrentUserProfile() async {
  final user = await getStoredUser();
  var name = _stringField(user, ['name', 'full_name', 'displayName']);
  if (name.isEmpty) {
    final first = _stringField(user, ['first_name', 'firstName']);
    final last = _stringField(user, ['last_name', 'lastName']);
    name = '$first $last'.trim();
  }
  final email = _stringField(user, ['email', 'mail']);
  if (name.isEmpty) name = email.isNotEmpty ? email : 'User';
  return UserProfile(
    name: name,
    email: email,
    initials: buildInitials(name, email),
  );
}

class UserProfile {
  final String name;
  final String email;
  final String initials;

  const UserProfile({
    required this.name,
    required this.email,
    required this.initials,
  });
}

String buildInitials(String name, String email) {
  final source = name.isNotEmpty
      ? name
      : (email.contains('@') ? email.split('@').first : email);
  final parts = source
      .trim()
      .split(RegExp(r'[\s._-]+'))
      .where((p) => p.isNotEmpty)
      .toList();
  if (parts.isEmpty) return 'U';
  if (parts.length == 1) {
    final p = parts.first;
    return p.substring(0, p.length >= 2 ? 2 : 1).toUpperCase();
  }
  return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
}

/// Authed POST mirroring `apiFetch()` with a method/body in web.
Future<dynamic> apiPost(
  String url,
  Object? jsonBody, {
  Duration timeout = _requestTimeout,
}) async {
  final response = await _sendWithAutoRefresh(
    (headers) => http.post(
      Uri.parse(url),
      headers: headers,
      body: jsonBody == null ? null : jsonEncode(jsonBody),
    ),
    timeout: timeout,
    isWrite: true,
  );
  if (response.statusCode == 401) {
    await handleUnauthorized();
    throw ApiException('Unauthorized', 401, code: 'UNAUTHORIZED');
  }
  dynamic body;
  try {
    body = response.body.isEmpty ? null : jsonDecode(response.body);
  } catch (_) {
    body = null;
  }
  if (response.statusCode < 200 || response.statusCode >= 300) {
    String message = 'Request failed';
    String? code;
    if (body is Map<String, dynamic>) {
      message =
          body['message']?.toString() ?? body['error']?.toString() ?? message;
      code = body['error']?.toString();
    }
    throw ApiException(message, response.statusCode, code: code);
  }
  return body;
}

/// Authed GET mirroring `apiFetch()` in web. Throws [ApiException] on error,
/// clears stored auth on 401 like the web client does.
Future<dynamic> apiGet(String url) async {
  final response = await _sendWithAutoRefresh(
    (headers) => http.get(Uri.parse(url), headers: headers),
  );
  if (response.statusCode == 401) {
    await handleUnauthorized();
    throw ApiException('Unauthorized', 401, code: 'UNAUTHORIZED');
  }
  dynamic body;
  try {
    body = jsonDecode(response.body);
  } catch (_) {
    body = null;
  }
  if (response.statusCode < 200 || response.statusCode >= 300) {
    String message = 'Request failed';
    String? code;
    Map<String, dynamic>? details;
    if (body is Map<String, dynamic>) {
      message =
          body['message']?.toString() ?? body['error']?.toString() ?? message;
      code = body['error']?.toString();
      if (body['details'] is Map<String, dynamic>) {
        details = body['details'] as Map<String, dynamic>;
      }
    }
    throw ApiException(
      message,
      response.statusCode,
      code: code,
      details: details,
    );
  }
  return body;
}

/// Downloads authenticated binary content while retaining token refresh and
/// centralized unauthorized handling used by ordinary API requests.
Future<ApiDownload> apiDownload(String url) async {
  final response = await _sendWithAutoRefresh(
    (headers) => http.get(Uri.parse(url), headers: headers),
    timeout: slowRequestTimeout,
  );
  if (response.statusCode == 401) {
    await handleUnauthorized();
    throw const ApiException('Unauthorized', 401, code: 'UNAUTHORIZED');
  }
  if (response.statusCode < 200 || response.statusCode >= 300) {
    Map<String, dynamic>? body;
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) body = decoded;
    } catch (_) {}
    throw ApiException(
      body?['message']?.toString() ??
          body?['error']?.toString() ??
          'Download failed',
      response.statusCode,
      code: body?['error']?.toString(),
    );
  }
  return ApiDownload(
    bytes: response.bodyBytes,
    contentType: response.headers['content-type'],
  );
}

/// Reuses successful GET responses for reference data that changes rarely.
/// Concurrent callers also share the same in-flight request.
Future<dynamic> apiGetCached(
  String url, {
  Duration maxAge = const Duration(minutes: 5),
}) {
  final now = DateTime.now();
  final cached = _getCache[url];
  if (cached != null && cached.expiresAt.isAfter(now)) {
    return cached.response;
  }

  late final Future<dynamic> request;
  request = apiGet(url).catchError((Object error, StackTrace stackTrace) {
    if (identical(_getCache[url]?.response, request)) {
      _getCache.remove(url);
    }
    Error.throwWithStackTrace(error, stackTrace);
  });
  _getCache[url] = _CachedGet(response: request, expiresAt: now.add(maxAge));
  return request;
}

/// Invalidates an exact cached URL and any cached query/detail URLs beneath it.
void invalidateApiGetCache(String urlPrefix) {
  _getCache.removeWhere((url, _) => url.startsWith(urlPrefix));
}

/// Authed PATCH mirroring `apiFetch()` with a PATCH method/body in web.
Future<dynamic> apiPatch(String url, Object? jsonBody) async {
  final response = await _sendWithAutoRefresh(
    (headers) => http.patch(
      Uri.parse(url),
      headers: headers,
      body: jsonBody == null ? null : jsonEncode(jsonBody),
    ),
    isWrite: true,
  );
  if (response.statusCode == 401) {
    await handleUnauthorized();
    throw ApiException('Unauthorized', 401, code: 'UNAUTHORIZED');
  }
  dynamic body;
  try {
    body = response.body.isEmpty ? null : jsonDecode(response.body);
  } catch (_) {
    body = null;
  }
  if (response.statusCode < 200 || response.statusCode >= 300) {
    String message = 'Request failed';
    String? code;
    Map<String, dynamic>? details;
    if (body is Map<String, dynamic>) {
      message =
          body['message']?.toString() ?? body['error']?.toString() ?? message;
      code = body['error']?.toString();
      if (body['details'] is Map<String, dynamic>) {
        details = body['details'] as Map<String, dynamic>;
      }
    }
    throw ApiException(
      message,
      response.statusCode,
      code: code,
      details: details,
    );
  }
  return body;
}

/// Authed DELETE mirroring `apiFetch()` with a DELETE method in web.
Future<dynamic> apiDelete(
  String url, {
  Object? jsonBody,
  Duration timeout = _requestTimeout,
}) async {
  final response = await _sendWithAutoRefresh(
    (headers) => http.delete(
      Uri.parse(url),
      headers: headers,
      body: jsonBody == null ? null : jsonEncode(jsonBody),
    ),
    timeout: timeout,
    isWrite: true,
  );
  if (response.statusCode == 401) {
    await handleUnauthorized();
    throw ApiException('Unauthorized', 401, code: 'UNAUTHORIZED');
  }
  dynamic body;
  try {
    body = response.body.isEmpty ? null : jsonDecode(response.body);
  } catch (_) {
    body = null;
  }
  if (response.statusCode < 200 || response.statusCode >= 300) {
    String message = 'Request failed';
    String? code;
    if (body is Map<String, dynamic>) {
      message =
          body['message']?.toString() ?? body['error']?.toString() ?? message;
      code = body['error']?.toString();
    }
    throw ApiException(message, response.statusCode, code: code);
  }
  return body;
}

Future<Map<String, String>> _authorizationHeaders() async {
  final headers = <String, String>{'Content-Type': 'application/json'};
  final token = await getToken();
  if (token != null && token.isNotEmpty) {
    headers['Authorization'] = 'Bearer $token';
  }
  return headers;
}

Future<http.Response> _sendWithAutoRefresh(
  Future<http.Response> Function(Map<String, String> headers) send, {
  Duration timeout = _requestTimeout,
  bool isWrite = false,
}) async {
  Future<http.Response> attempt() async => _withConnectionHandling(
    send(await _authorizationHeaders()),
    timeout: timeout,
    isWrite: isWrite,
  );

  final response = await attempt();
  if (response.statusCode != _unauthorizedStatus) return response;

  try {
    await refreshToken();
  } catch (error) {
    if (_isSessionEnded(error)) await handleUnauthorized();
    rethrow;
  }

  return attempt();
}

/// Mirrors `login()` in finora-web/src/api/auth.ts.
Future<Map<String, dynamic>> login({
  required String email,
  required String password,
}) async {
  final derived = derivePasswordSha256(password, ApiConfig.authSaltBase64);
  final installationId = await _getInstallationId();

  final response = await _withConnectionHandling(
    http.post(
      Uri.parse(_loginUrl()),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'email': email,
        'password': derived,
        'device': {
          'installation_id': installationId,
          'platform': _devicePlatform(),
        },
      }),
    ),
  );

  Map<String, dynamic>? body;
  try {
    final decoded = jsonDecode(response.body);
    if (decoded is Map<String, dynamic>) body = decoded;
  } catch (_) {
    body = null;
  }

  if (response.statusCode < 200 || response.statusCode >= 300) {
    final message =
        body?['message']?.toString() ??
        body?['error']?.toString() ??
        'Login request failed';
    throw ApiException(
      message,
      response.statusCode,
      code: body?['error']?.toString(),
      details: body?['details'] is Map<String, dynamic>
          ? body!['details'] as Map<String, dynamic>
          : null,
    );
  }

  final token = body?['token']?.toString();
  if (token != null && token.isNotEmpty) {
    final user = body?['user'] is Map<String, dynamic>
        ? body!['user'] as Map<String, dynamic>
        : null;
    await setToken(token, user, body?['refreshToken']?.toString());
    unawaited(startOfflineSession());
  }

  return body ?? <String, dynamic>{'ok': true};
}

Future<Map<String, dynamic>>? _refreshRequest;

/// Exchanges the stored refresh credential for a new access/refresh pair.
/// Callers stop waiting after [waitTimeout], but the shared request continues
/// so a late reply is still saved instead of losing the rotated credential.
Future<Map<String, dynamic>> refreshToken({
  Duration waitTimeout = _refreshWaitTimeout,
}) => _sharedRefreshRequest().timeout(
  waitTimeout,
  onTimeout: () => throw const ApiException(
    _connectionMessage,
    _networkErrorStatus,
    code: _timeoutErrorCode,
  ),
);

Future<Map<String, dynamic>> _sharedRefreshRequest() {
  final activeRequest = _refreshRequest;
  if (activeRequest != null) return activeRequest;

  late final Future<Map<String, dynamic>> request;
  request = _requestTokenRefresh().whenComplete(() {
    if (identical(_refreshRequest, request)) _refreshRequest = null;
  });
  _refreshRequest = request;
  return request;
}

Future<Map<String, dynamic>> _requestTokenRefresh() async {
  final storedRefreshToken = await _getRefreshToken();
  if (storedRefreshToken == null || storedRefreshToken.isEmpty) {
    throw const ApiException(
      'No refresh token available',
      401,
      code: 'MISSING_REFRESH_TOKEN',
    );
  }

  final response = await _withConnectionHandling(
    http.post(
      Uri.parse('${ApiConfig.apiBase}/api/v1/auth/refresh'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'refreshToken': storedRefreshToken}),
    ),
    timeout: _refreshRequestTimeout,
  );

  Map<String, dynamic>? body;
  try {
    final decoded = jsonDecode(response.body);
    if (decoded is Map<String, dynamic>) body = decoded;
  } catch (_) {
    body = null;
  }

  if (response.statusCode < 200 || response.statusCode >= 300) {
    throw ApiException(
      response.statusCode >= _serverErrorStatus
          ? _serverUnavailableMessage
          : body?['message']?.toString() ?? 'Token refresh failed',
      response.statusCode,
      code: body?['error']?.toString(),
    );
  }

  final token = body?['token']?.toString();
  final nextRefreshToken = body?['refreshToken']?.toString();
  if (token == null ||
      token.isEmpty ||
      nextRefreshToken == null ||
      nextRefreshToken.isEmpty) {
    throw const ApiException(
      'The server returned invalid refresh credentials',
      500,
    );
  }

  final user = body?['user'] is Map<String, dynamic>
      ? body!['user'] as Map<String, dynamic>
      : null;
  // A late reply must not restore a session after sign-out or an account switch.
  if (await _getRefreshToken() != storedRefreshToken) {
    throw const ApiException(
      'Your session changed. Please try again.',
      _networkErrorStatus,
      code: 'SESSION_CHANGED',
    );
  }
  await setToken(token, user, nextRefreshToken);
  return body!;
}

/// Mirrors `signup()` in finora-web/src/api/auth.ts.
/// Returns the registered email; stores it as the pending verification email.
Future<String> signup({
  required String name,
  required String email,
  required String password,
  required bool termsAccepted,
  required bool privacyAccepted,
}) async {
  final derived = derivePasswordSha256(password, ApiConfig.authSaltBase64);

  final response = await _withConnectionHandling(
    http.post(
      Uri.parse('${ApiConfig.apiBase}/api/v1/auth/signup'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'name': name,
        'email': email,
        'password': derived,
        'terms_accepted': termsAccepted,
        'privacy_accepted': privacyAccepted,
      }),
    ),
  );

  Map<String, dynamic>? body;
  try {
    final decoded = jsonDecode(response.body);
    if (decoded is Map<String, dynamic>) body = decoded;
  } catch (_) {
    body = null;
  }

  if (response.statusCode < 200 || response.statusCode >= 300) {
    final message =
        body?['message']?.toString() ??
        body?['error']?.toString() ??
        'Signup request failed';
    throw ApiException(
      message,
      response.statusCode,
      code: body?['error']?.toString(),
      details: body?['details'] is Map<String, dynamic>
          ? body!['details'] as Map<String, dynamic>
          : null,
    );
  }

  final registeredEmail = body?['email']?.toString() ?? email;
  await setPendingVerificationEmail(registeredEmail);
  return registeredEmail;
}

/// Mirrors `requestPasswordReset()` in finora-web/src/api/auth.ts.
Future<void> requestPasswordReset(String email) async {
  final response = await _withConnectionHandling(
    http.post(
      Uri.parse('${ApiConfig.apiBase}/api/v1/auth/password/forgot'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'email': email}),
    ),
  );

  Map<String, dynamic>? body;
  try {
    final decoded = jsonDecode(response.body);
    if (decoded is Map<String, dynamic>) body = decoded;
  } catch (_) {
    body = null;
  }

  if (response.statusCode < 200 || response.statusCode >= 300) {
    final message =
        body?['message']?.toString() ??
        body?['error']?.toString() ??
        'Could not request a password reset';
    throw ApiException(
      message,
      response.statusCode,
      code: body?['error']?.toString(),
      details: body?['details'] is Map<String, dynamic>
          ? body!['details'] as Map<String, dynamic>
          : null,
    );
  }
}

/// Mirrors `changePassword()` in finora-web/src/api/auth.ts.
/// Hashes both passwords with the auth salt before PATCHing them.
Future<void> changePassword({
  required String currentPassword,
  required String newPassword,
}) async {
  final currentPasswordHash = derivePasswordSha256(
    currentPassword,
    ApiConfig.authSaltBase64,
  );
  final newPasswordHash = derivePasswordSha256(
    newPassword,
    ApiConfig.authSaltBase64,
  );
  await apiPatch('${ApiConfig.apiBase}/api/v1/auth/password', {
    'current_password': currentPasswordHash,
    'new_password': newPasswordHash,
  });
}

/// Mirrors `verifyEmailToken()` in finora-web/src/api/auth.ts.
Future<void> verifyEmailToken(String token) async {
  final url = Uri.parse(
    '${ApiConfig.apiBase}/api/v1/auth/email/verify?token=$token',
  );
  final response = await _withConnectionHandling(http.get(url));

  Map<String, dynamic>? body;
  try {
    final decoded = jsonDecode(response.body);
    if (decoded is Map<String, dynamic>) body = decoded;
  } catch (_) {
    body = null;
  }

  if (response.statusCode < 200 || response.statusCode >= 300) {
    throw ApiException(
      body?['message']?.toString() ?? 'Email verification failed',
      response.statusCode,
      code: body?['error']?.toString(),
      details: body?['details'] is Map<String, dynamic>
          ? body!['details'] as Map<String, dynamic>
          : null,
    );
  }

  await clearPendingVerificationEmail();
}

/// Mirrors `resendVerificationEmail()` in finora-web/src/api/auth.ts.
Future<void> resendVerificationEmail(String email) async {
  final response = await _withConnectionHandling(
    http.post(
      Uri.parse('${ApiConfig.apiBase}/api/v1/auth/email/resend'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'email': email}),
    ),
  );

  Map<String, dynamic>? body;
  try {
    final decoded = jsonDecode(response.body);
    if (decoded is Map<String, dynamic>) body = decoded;
  } catch (_) {
    body = null;
  }

  if (response.statusCode < 200 || response.statusCode >= 300) {
    throw ApiException(
      body?['message']?.toString() ?? 'Could not resend verification email',
      response.statusCode,
      code: body?['error']?.toString(),
      details: body?['details'] is Map<String, dynamic>
          ? body!['details'] as Map<String, dynamic>
          : null,
    );
  }

  await setPendingVerificationEmail(email);
}
