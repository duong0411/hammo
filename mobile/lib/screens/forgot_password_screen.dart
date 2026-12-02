import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/theme/app_theme.dart';
import '../services/auth_service.dart';
import '../widgets/auth_scaffold.dart';

class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _emailCtrl = TextEditingController();
  final _codeCtrl = TextEditingController();
  final _newPassCtrl = TextEditingController();

  bool _stepTwo = false;
  bool _requiresOtp = true;
  bool _loading = false;
  String? _error;
  String? _info;
  String? _devCodeHint;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _codeCtrl.dispose();
    _newPassCtrl.dispose();
    super.dispose();
  }

  Future<void> _requestReset() async {
    final input = _emailCtrl.text.trim();
    if (input.isEmpty) {
      setState(() => _error = 'Vui lòng nhập email hoặc số điện thoại');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _info = null;
      _devCodeHint = null;
    });
    try {
      final res =
          await context.read<AuthService>().requestPasswordReset(input);
      if (mounted) {
        setState(() {
          _stepTwo = true;
          _requiresOtp = res.requiresOtp;
          _info = res.requiresOtp
              ? '${res.message} (hiệu lực ${res.expiresInMinutes} phút)'
              : res.message;
          _devCodeHint = res.devResetCode;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString().replaceFirst('Exception: ', '');
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _resetPassword() async {
    if (_requiresOtp && _codeCtrl.text.trim().isEmpty) {
      setState(() => _error = 'Vui lòng nhập mã xác nhận');
      return;
    }
    if (_newPassCtrl.text.length < 6) {
      setState(() => _error = 'Mật khẩu mới tối thiểu 6 ký tự');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await context.read<AuthService>().resetPassword(
            email: _emailCtrl.text,
            code: _requiresOtp ? _codeCtrl.text : '',
            newPassword: _newPassCtrl.text,
          );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Đặt lại mật khẩu thành công. Vui lòng đăng nhập.'),
          ),
        );
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString().replaceFirst('Exception: ', '');
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthScaffold(
      title: 'Khôi phục mật khẩu',
      subtitle: 'Hỗ trợ cả MongoDB tunnel (Email/SĐT) và Docker Auth OTP',
      onApiEdited: () => setState(() {}),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _emailCtrl,
            enabled: !_stepTwo,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(
              labelText: 'Email hoặc Số điện thoại đã đăng ký',
              prefixIcon: Icon(Icons.email_outlined),
            ),
          ),
          if (_stepTwo) ...[
            if (_requiresOtp) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _codeCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Mã xác nhận (6 chữ số)',
                  prefixIcon: Icon(Icons.pin_outlined),
                ),
              ),
            ],
            const SizedBox(height: 12),
            TextField(
              controller: _newPassCtrl,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Mật khẩu mới (tối thiểu 6 ký tự)',
                prefixIcon: Icon(Icons.lock_reset_rounded),
              ),
            ),
          ],
          if (_info != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppTheme.safe.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppTheme.safe.withValues(alpha: 0.4)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _info!,
                    style: const TextStyle(color: AppTheme.safe, fontSize: 13),
                  ),
                  if (_devCodeHint != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Dev mode code: $_devCodeHint',
                      style: const TextStyle(
                        color: AppTheme.amber,
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              style: const TextStyle(color: AppTheme.danger, fontSize: 13),
            ),
          ],
          const SizedBox(height: 18),
          ElevatedButton(
            onPressed:
                _loading ? null : (_stepTwo ? _resetPassword : _requestReset),
            child: _loading
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: Colors.black,
                    ),
                  )
                : Text(_stepTwo ? 'Đặt lại mật khẩu' : 'Tiếp tục'),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Quay lại'),
          ),
        ],
      ),
    );
  }
}
