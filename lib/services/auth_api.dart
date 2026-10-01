import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/api.dart';
import '../main.dart' show navigatorKey;

const String _tokenKey = 'finora.token';
const String _refreshTokenKey = 'finora.refreshToken';
const String _userKey = 'finora.user';
const String _pendingVerificationEmailKey = 'finora.pendingVerificationEmail';
const MethodChannel _messageSyncChannel = MethodChannel(
  'com.finora.finora_app/message_sync',
);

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

/// Centralized 401 handler: clears stored auth and redirects to /login.
/// Uses [navigatorKey] so it works without a BuildContext.
Future<void> handleUnauthorized() async {
  await clearAuth();
  final navigator = navigatorKey.currentState;
  if (navigator != null) {
    navigator.pushNamedAndRemoveUntil('/login', (_) => false);
  }
}

String _loginUrl() => '${ApiConfig.apiBase}/api/v1/auth/login';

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

Future<void> setToken(
  String token, [
  Map<String, dynamic>? user,
  String? refreshToken,
]) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(_tokenKey, token);
  if (refreshToken != null && refreshToken.isNotEmpty) {
    await prefs.setString(_refreshTokenKey, refreshToken);
  }
  if (user != null) {
    await prefs.setString(_userKey, jsonEncode(user));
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
  final prefs = await SharedPreferences.getInstance();
  return prefs.getString(_tokenKey);
}

Future<String?> _getRefreshToken() async {
  final prefs = await SharedPreferences.getInstance();
  return prefs.getString(_refreshTokenKey);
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
  try {
    await _messageSyncChannel.invokeMethod<bool>(
      'setAutomaticMessageSyncEnabled',
      {'enabled': false},
    );
  } on MissingPluginException {
    // Non-Android builds do not register the native message-sync channel.
  }
  final prefs = await SharedPreferences.getInstance();
  await prefs.remove(_tokenKey);
  await prefs.remove(_refreshTokenKey);
  await prefs.remove(_userKey);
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
/// carries an `exp` claim, it has not expired yet.
Future<bool> isAuthenticated() async {
  final token = await getToken();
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
    await refreshToken();
    return true;
  } catch (_) {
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
Future<dynamic> apiPost(String url, Object? jsonBody) async {
  final response = await _sendWithAutoRefresh(
    (headers) => http.post(
      Uri.parse(url),
      headers: headers,
      body: jsonBody == null ? null : jsonEncode(jsonBody),
    ),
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

/// Authed PATCH mirroring `apiFetch()` with a PATCH method/body in web.
Future<dynamic> apiPatch(String url, Object? jsonBody) async {
  final response = await _sendWithAutoRefresh(
    (headers) => http.patch(
      Uri.parse(url),
      headers: headers,
      body: jsonBody == null ? null : jsonEncode(jsonBody),
    ),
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
Future<dynamic> apiDelete(String url, {Object? jsonBody}) async {
  final response = await _sendWithAutoRefresh(
    (headers) => http.delete(
      Uri.parse(url),
      headers: headers,
      body: jsonBody == null ? null : jsonEncode(jsonBody),
    ),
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
  Future<http.Response> Function(Map<String, String> headers) send,
) async {
  var response = await send(await _authorizationHeaders());
  if (response.statusCode != 401) return response;

  try {
    await refreshToken();
  } catch (_) {
    await handleUnauthorized();
    rethrow;
  }

  response = await send(await _authorizationHeaders());
  return response;
}

/// Mirrors `login()` in finora-web/src/api/auth.ts.
Future<Map<String, dynamic>> login({
  required String email,
  required String password,
}) async {
  final derived = derivePasswordSha256(password, ApiConfig.authSaltBase64);

  final response = await http.post(
    Uri.parse(_loginUrl()),
    headers: {'Content-Type': 'application/json'},
    body: jsonEncode({'email': email, 'password': derived}),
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
  }

  return body ?? <String, dynamic>{'ok': true};
}

Future<Map<String, dynamic>>? _refreshRequest;

/// Exchanges the stored refresh credential for a new access/refresh pair.
Future<Map<String, dynamic>> refreshToken() {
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

  final response = await http.post(
    Uri.parse('${ApiConfig.apiBase}/api/v1/auth/refresh'),
    headers: {'Content-Type': 'application/json'},
    body: jsonEncode({'refreshToken': storedRefreshToken}),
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
      body?['message']?.toString() ?? 'Token refresh failed',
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

  final response = await http.post(
    Uri.parse('${ApiConfig.apiBase}/api/v1/auth/signup'),
    headers: {'Content-Type': 'application/json'},
    body: jsonEncode({
      'name': name,
      'email': email,
      'password': derived,
      'terms_accepted': termsAccepted,
      'privacy_accepted': privacyAccepted,
    }),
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
  final response = await http.post(
    Uri.parse('${ApiConfig.apiBase}/api/v1/auth/password/forgot'),
    headers: {'Content-Type': 'application/json'},
    body: jsonEncode({'email': email}),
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
  final response = await http.get(url);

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
  final response = await http.post(
    Uri.parse('${ApiConfig.apiBase}/api/v1/auth/email/resend'),
    headers: {'Content-Type': 'application/json'},
    body: jsonEncode({'email': email}),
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
