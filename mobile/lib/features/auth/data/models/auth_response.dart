import 'user_model.dart';

class AuthResponse<T> {
  final bool success;
  final String message;
  final T? data;

  AuthResponse({required this.success, required this.message, this.data});

  factory AuthResponse.fromJson(
    Map<String, dynamic> json,
    T Function(Object? json) fromJsonT,
  ) {
    return AuthResponse<T>(
      success: json['success'] == true,
      message: json['message']?.toString() ?? '',
      data: json['data'] != null ? fromJsonT(json['data']) : null,
    );
  }
}

class RegistrationData {
  final UserModel user;
  final String? maskedEmail;
  final String? deliveryChannel;
  final String? deliveryStatus;

  RegistrationData({
    required this.user,
    this.maskedEmail,
    this.deliveryChannel,
    this.deliveryStatus,
  });

  factory RegistrationData.fromJson(Map<String, dynamic> json) {
    return RegistrationData(
      user: UserModel.fromJson(json),
      maskedEmail: _stringOrNull(json['masked_email']),
      deliveryChannel: _stringOrNull(json['delivery_channel']),
      deliveryStatus: _stringOrNull(json['delivery_status']),
    );
  }

  static String? _stringOrNull(dynamic value) {
    if (value == null) return null;
    final s = value.toString().trim();
    return s.isEmpty ? null : s;
  }
}

class LoginData {
  final String accessToken;
  final String tokenType;
  final bool verificationRequired;
  /// Server-authoritative masked email for OTP delivery display.
  /// Distinguishes the delivery destination from the login identifier.
  final String? maskedEmail;
  /// "email" when OTP is sent by email; null when verification is not required.
  final String? deliveryChannel;

  LoginData({
    required this.accessToken,
    required this.tokenType,
    this.verificationRequired = false,
    this.maskedEmail,
    this.deliveryChannel,
  });

  factory LoginData.fromJson(Map<String, dynamic> json) {
    return LoginData(
      accessToken: json['access_token']?.toString() ?? '',
      tokenType: json['token_type']?.toString() ?? 'bearer',
      verificationRequired: json['verification_required'] == true,
      maskedEmail: _stringOrNull(json['masked_email']),
      deliveryChannel: _stringOrNull(json['delivery_channel']),
    );
  }

  static String? _stringOrNull(dynamic value) {
    if (value == null) return null;
    final s = value.toString().trim();
    return s.isEmpty ? null : s;
  }
}
