import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/config.dart';
import '../models/user_model.dart';

class ForgotPasswordResult {
  final String message;
  final int expiresInMinutes;
  final String? devResetCode;
  final bool requiresOtp;

  const ForgotPasswordResult({
    required this.message,
    required this.expiresInMinutes,
    this.devResetCode,
    this.requiresOtp = true,
  });
}

class AuthService extends ChangeNotifier {
  static const _tokenKey = 'hammo_auth_token';
  static const _userKey = 'hammo_auth_user';

  String? _token;
  UserModel? _user;

  String? get token => _token;
  UserModel? get currentUser => _user;
  bool get isLoggedIn => _token != null && _user != null;

  Uri _uri(String path) => Uri.parse('${AppConfig.apiBase}$path');

  Map<String, String> _headers({bool auth = false}) => {
        'Content-Type': 'application/json',
        if (auth && _token != null && _token!.isNotEmpty)
          'Authorization': 'Bearer $_token',
      };

  Future<void> loadSession() async {
    final p = await SharedPreferences.getInstance();
    final t = p.getString(_tokenKey);
    final rawUser = p.getString(_userKey);
    if (t == null || t.isEmpty || rawUser == null || rawUser.isEmpty) return;
    try {
      _token = t;
      _user = UserModel.fromJson(jsonDecode(rawUser) as Map<String, dynamic>);
      await AppConfig.setChipId(_user!.chipId);
      notifyListeners();
    } catch (_) {
      _token = null;
      _user = null;
    }
  }

  Future<void> _saveSession(String token, UserModel user) async {
    _token = token;
    _user = user;
    final p = await SharedPreferences.getInstance();
    await p.setString(_tokenKey, token);
    await p.setString(_userKey, jsonEncode(user.toJson()));
    await AppConfig.setChipId(user.chipId);
    notifyListeners();
  }

  Future<void> login({
    required String email,
    required String password,
  }) async {
    final res = await http
        .post(
          _uri('/api/auth/login'),
          headers: _headers(),
          body: jsonEncode({
            'email': email.trim(),
            'password': password,
          }),
        )
        .timeout(const Duration(seconds: 12));

    final body = _decodeJson(res.body);
    if (res.statusCode != 200 || body['success'] != true) {
      throw Exception(body['message'] ?? 'Đăng nhập thất bại');
    }
    final data = body['data'] as Map<String, dynamic>;
    final user = UserModel.fromJson(data['user'] as Map<String, dynamic>);
    await _saveSession(data['token'].toString(), user);
  }

  Future<void> register({
    required String name,
    required String email,
    required String phone,
    required String password,
    required String chipId,
  }) async {
    final res = await http
        .post(
          _uri('/api/auth/register'),
          headers: _headers(),
          body: jsonEncode({
            'name': name.trim(),
            'email': email.trim(),
            'phone': phone.trim(),
            'password': password,
            'chipId': chipId.trim().isEmpty ? 'hammo' : chipId.trim(),
          }),
        )
        .timeout(const Duration(seconds: 12));

    final body = _decodeJson(res.body);
    if ((res.statusCode != 201 && res.statusCode != 200) ||
        body['success'] != true) {
      throw Exception(body['message'] ?? 'Đăng ký thất bại');
    }
    final data = body['data'] as Map<String, dynamic>;
    final user = UserModel.fromJson(data['user'] as Map<String, dynamic>);
    await _saveSession(data['token'].toString(), user);
  }

  Future<void> updateChipId(String chipId) async {
    final cleaned = chipId.trim();
    if (cleaned.isEmpty) {
      throw Exception('Chip ID không được để trống');
    }
    await AppConfig.setChipId(cleaned);
    if (_user != null) {
      _user = _user!.copyWith(chipId: cleaned);
      final p = await SharedPreferences.getInstance();
      await p.setString(_userKey, jsonEncode(_user!.toJson()));
      notifyListeners();
    }
    if (_token == null) return;
    try {
      final res = await http
          .put(
            _uri('/api/auth/chip-id'),
            headers: _headers(auth: true),
            body: jsonEncode({'chipId': cleaned}),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final body = _decodeJson(res.body);
        if (body['success'] == true) {
          final data = body['data'] as Map<String, dynamic>;
          final user =
              UserModel.fromJson(data['user'] as Map<String, dynamic>);
          _user = user;
          final p = await SharedPreferences.getInstance();
          await p.setString(_userKey, jsonEncode(user.toJson()));
          notifyListeners();
        }
      }
    } catch (_) {
      // Đã lưu cục bộ nếu backend tạm offline
    }
  }

  Future<ForgotPasswordResult> requestPasswordReset(String email) async {
    final res = await http
        .post(
          _uri('/api/auth/forgot-password'),
          headers: _headers(),
          body: jsonEncode({'email': email.trim()}),
        )
        .timeout(const Duration(seconds: 12));

    // alot-backend (https://duynguyen.io.vn) không có /forgot-password mà reset trực tiếp qua /reset-password
    if (res.statusCode == 404) {
      return const ForgotPasswordResult(
        message: 'Nhập mật khẩu mới cho tài khoản của bạn',
        expiresInMinutes: 15,
        requiresOtp: false,
      );
    }

    final body = _decodeJson(res.body);
    if (res.statusCode != 200 || body['success'] != true) {
      throw Exception(body['message'] ?? 'Không tạo được mã khôi phục');
    }
    final data = (body['data'] as Map<String, dynamic>?) ?? {};
    return ForgotPasswordResult(
      message: body['message']?.toString() ?? 'Đã gửi mã xác nhận',
      expiresInMinutes: (data['expiresInMinutes'] as num?)?.toInt() ?? 15,
      devResetCode: data['devResetCode']?.toString(),
      requiresOtp: true,
    );
  }

  Future<void> resetPassword({
    required String email,
    String code = '',
    required String newPassword,
  }) async {
    final payload = <String, dynamic>{
      'email': email.trim(),
      'newPassword': newPassword,
      if (code.trim().isNotEmpty) 'code': code.trim(),
    };
    final res = await http
        .post(
          _uri('/api/auth/reset-password'),
          headers: _headers(),
          body: jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 12));

    final body = _decodeJson(res.body);
    if (res.statusCode != 200 || body['success'] != true) {
      throw Exception(body['message'] ?? 'Đặt lại mật khẩu thất bại');
    }
  }

  Future<void> logout() async {
    _token = null;
    _user = null;
    final p = await SharedPreferences.getInstance();
    await p.remove(_tokenKey);
    await p.remove(_userKey);
    notifyListeners();
  }

  Map<String, dynamic> _decodeJson(String raw) {
    try {
      final d = jsonDecode(raw);
      if (d is Map<String, dynamic>) return d;
    } catch (_) {}
    return {'success': false, 'message': 'Phản hồi không hợp lệ từ server'};
  }
}
