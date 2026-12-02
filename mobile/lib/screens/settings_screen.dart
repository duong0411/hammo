import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/alerts/mine_alert.dart';
import '../core/config.dart';
import '../core/theme/app_theme.dart';
import '../services/auth_service.dart';
import '../services/mqtt_service.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _chipCtrl;
  late final TextEditingController _apiCtrl;
  late final TextEditingController _wssCtrl;
  late final TextEditingController _mqttUserCtrl;
  late final TextEditingController _mqttPassCtrl;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _chipCtrl = TextEditingController(text: AppConfig.chipId);
    _apiCtrl = TextEditingController(text: AppConfig.apiBase);
    _wssCtrl = TextEditingController(text: AppConfig.mqttWss);
    _mqttUserCtrl = TextEditingController(text: AppConfig.mqttUser);
    _mqttPassCtrl = TextEditingController(text: AppConfig.mqttPass);
  }

  @override
  void dispose() {
    _chipCtrl.dispose();
    _apiCtrl.dispose();
    _wssCtrl.dispose();
    _mqttUserCtrl.dispose();
    _mqttPassCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveAll() async {
    setState(() => _saving = true);
    try {
      final auth = context.read<AuthService>();
      final mqtt = context.read<MqttService>();
      await AppConfig.setApiBase(_apiCtrl.text);
      await AppConfig.setMqttConfig(
        wssUrl: _wssCtrl.text,
        username: _mqttUserCtrl.text,
        password: _mqttPassCtrl.text,
      );
      await auth.updateChipId(_chipCtrl.text);
      await mqtt.reconnect();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Đã lưu cấu hình & kết nối lại MQTT'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Lỗi: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthService>();
    final user = auth.currentUser;

    return Scaffold(
      appBar: AppBar(title: const Text('Cài đặt & Kết nối')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (user != null)
            Card(
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: AppTheme.amber.withValues(alpha: 0.2),
                  child: const Icon(Icons.person, color: AppTheme.amber),
                ),
                title: Text(
                  user.name,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  '${user.email}${user.phone.isNotEmpty ? ' • ${user.phone}' : ''}',
                ),
              ),
            ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'THIẾT BỊ & MQTT WSS',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                      color: AppTheme.amber,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _chipCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Chip ID (khớp firmware Receiver.ino)',
                      helperText: 'Mặc định: hammo (tele/hammo_*/status)',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _wssCtrl,
                    decoration: const InputDecoration(
                      labelText: 'MQTT WSS URL',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _mqttUserCtrl,
                    decoration: const InputDecoration(
                      labelText: 'MQTT Username (để trống nếu broker mở)',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _mqttPassCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'MQTT Password (tùy chọn)',
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'AUTH BACKEND (DOCKER)',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                      color: AppTheme.amber,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _apiCtrl,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(
                      labelText: 'API Base URL',
                    ),
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton(
                    onPressed: _saving ? null : _saveAll,
                    child: _saving
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: Colors.black,
                            ),
                          )
                        : const Text('Lưu & Kết nối lại'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  OutlinedButton.icon(
                    onPressed: () async {
                      await MineAlert.instance.requestPermission();
                      await MineAlert.instance.showNotification(
                        id: 92999,
                        title: 'Kiểm tra cảnh báo HamMo',
                        body:
                            'Thông báo cục bộ hoạt động bình thường cho chip ${AppConfig.chipId}.',
                      );
                    },
                    icon: const Icon(Icons.notifications_active_outlined),
                    label: const Text('Thử thông báo cảnh báo'),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.danger,
                      side: const BorderSide(color: AppTheme.danger),
                    ),
                    onPressed: () async {
                      await context.read<MqttService>().disconnect();
                      await auth.logout();
                      if (context.mounted) Navigator.pop(context);
                    },
                    icon: const Icon(Icons.logout_rounded),
                    label: const Text('Đăng xuất'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
