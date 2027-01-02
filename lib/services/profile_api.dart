import '../constants/api.dart';
import 'auth_api.dart';

/// Port of finora-web/src/api/profile.ts.
///
/// Fetches the authenticated user's full profile from `/api/v1/users/me`.

class UserProfileDetail {
  final int? id;
  final int authUserId;
  final String fullName;
  final String email;
  final String? mobileNumber;
  final String? profileImage;
  final String currencyCode;
  final String timezone;
  final int? salaryCycleDay;
  final String? dateOfBirth;
  final bool aiConsentGranted;
  final String? createdAt;
  final String? updatedAt;

  const UserProfileDetail({
    this.id,
    required this.authUserId,
    required this.fullName,
    required this.email,
    this.mobileNumber,
    this.profileImage,
    this.currencyCode = 'INR',
    this.timezone = 'Asia/Kolkata',
    this.salaryCycleDay,
    this.dateOfBirth,
    this.aiConsentGranted = false,
    this.createdAt,
    this.updatedAt,
  });

  factory UserProfileDetail.fromJson(Map<String, dynamic> json) {
    return UserProfileDetail(
      id: (json['id'] as num?)?.toInt(),
      authUserId: (json['auth_user_id'] as num?)?.toInt() ?? 0,
      fullName: json['full_name']?.toString() ?? '',
      email: json['email']?.toString() ?? '',
      mobileNumber: json['mobile_number']?.toString(),
      profileImage: json['profile_image']?.toString(),
      currencyCode: json['currency_code']?.toString() ?? 'INR',
      timezone: json['timezone']?.toString() ?? 'Asia/Kolkata',
      salaryCycleDay: (json['salary_cycle_day'] as num?)?.toInt(),
      dateOfBirth: json['date_of_birth']?.toString(),
      aiConsentGranted: json['ai_consent_granted'] == true,
      createdAt: json['created_at']?.toString(),
      updatedAt: json['updated_at']?.toString(),
    );
  }
}

Future<UserProfileDetail> getUserProfile() async {
  if (await isGuestSession()) {
    return const UserProfileDetail(authUserId: 0, fullName: 'Guest', email: '');
  }
  final body = await apiGet('${ApiConfig.apiBase}/api/v1/users/me');
  final data = body is Map<String, dynamic> ? body['data'] ?? body : body;
  if (data is! Map<String, dynamic>) {
    throw ApiException('Could not load profile', 0);
  }
  if (data['full_name'] is! String || data['email'] is! String) {
    throw ApiException('Could not load profile', 0);
  }
  return UserProfileDetail.fromJson(data);
}

class UpdateUserProfileData {
  final String fullName;
  final String? mobileNumber;
  final String? profileImage;
  final String currencyCode;
  final String timezone;
  final int? salaryCycleDay;
  final String? dateOfBirth;

  const UpdateUserProfileData({
    required this.fullName,
    this.mobileNumber,
    this.profileImage,
    this.currencyCode = 'INR',
    this.timezone = 'Asia/Kolkata',
    this.salaryCycleDay,
    this.dateOfBirth,
  });

  Map<String, dynamic> toJson() => {
    'full_name': fullName,
    'mobile_number': mobileNumber,
    'profile_image': profileImage,
    'currency_code': currencyCode,
    'timezone': timezone,
    'salary_cycle_day': salaryCycleDay,
    'date_of_birth': dateOfBirth,
  };
}

Future<UserProfileDetail> updateUserProfile(UpdateUserProfileData data) async {
  final body = await apiPatch(
    '${ApiConfig.apiBase}/api/v1/users/me',
    data.toJson(),
  );
  final response = body is Map<String, dynamic> ? body['data'] ?? body : body;
  if (response is! Map<String, dynamic>) {
    throw ApiException('Could not update profile', 0);
  }
  if (response['full_name'] is! String || response['email'] is! String) {
    throw ApiException('Could not update profile', 0);
  }
  final updated = UserProfileDetail.fromJson(response);
  // Keep the locally cached auth user name in sync with the saved profile.
  await updateStoredUserProfile({
    'name': updated.fullName,
    'full_name': updated.fullName,
    'email': updated.email,
    'mobile_number': updated.mobileNumber,
    'profile_image': updated.profileImage,
    'currency_code': updated.currencyCode,
    'timezone': updated.timezone,
    'salary_cycle_day': updated.salaryCycleDay,
    'date_of_birth': updated.dateOfBirth,
  });
  return updated;
}
