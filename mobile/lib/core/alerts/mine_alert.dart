import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../../models/mine_state.dart';

class MineAlert {
  MineAlert._();
  static final MineAlert instance = MineAlert._();

  static const _channelId = 'hammo_safety_alert';
  static const _channelName = 'Cảnh báo an toàn hầm mỏ';

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  String _lastAlertKey = '';
  DateTime _lastAlertTime = DateTime.fromMillisecondsSinceEpoch(0);
  static const _cooldown = Duration(seconds: 30);

  Future<void> init() async {
    if (_ready) return;
    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const ios = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    await _plugin.initialize(
      settings: const InitializationSettings(android: android, iOS: ios),
    );
    final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    await androidPlugin?.createNotificationChannel(
      const AndroidNotificationChannel(
        _channelId,
        _channelName,
        description: 'Cảnh báo khí CO/CH4, ngã SOS và mất kết nối LoRa',
        importance: Importance.max,
        playSound: true,
        enableVibration: true,
      ),
    );
    _ready = true;
  }

  Future<void> requestPermission() async {
    try {
      await init();
      await _plugin
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
      await _plugin
          .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin>()
          ?.requestPermissions(alert: true, badge: true, sound: true);
    } catch (e) {
      if (kDebugMode) debugPrint('MineAlert permission: $e');
    }
  }

  Future<void> evaluateAndNotify(MineState state) async {
    final level = state.alertLevel;
    if (level == MineAlertLevel.ok || level == MineAlertLevel.warming) {
      _lastAlertKey = '';
      return;
    }

    // Chỉ bắn thông báo cục bộ khi thực sự có dữ liệu cảnh báo hoặc mất kết nối sau khi đã có dữ liệu
    if (level == MineAlertLevel.offline && !state.hasData) return;

    final key = '${level.name}:${state.alertHeadline}';
    final now = DateTime.now();
    if (key == _lastAlertKey && now.difference(_lastAlertTime) < _cooldown) {
      return;
    }
    _lastAlertKey = key;
    _lastAlertTime = now;

    if (level == MineAlertLevel.danger || level == MineAlertLevel.warn) {
      try {
        await SystemSound.play(SystemSoundType.alert);
        await HapticFeedback.heavyImpact();
      } catch (_) {}
    }

    final int id = level == MineAlertLevel.danger
        ? 92001
        : (level == MineAlertLevel.warn ? 92002 : 92003);

    await showNotification(
      id: id,
      title: '⚠ ${state.alertHeadline}',
      body: '${state.chipId}: ${state.alertSubtitle}',
    );
  }

  Future<void> showNotification({
    required int id,
    required String title,
    required String body,
  }) async {
    try {
      await init();
      await _plugin.show(
        id: id,
        title: title,
        body: body,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            _channelId,
            _channelName,
            channelDescription:
                'Cảnh báo khí CO/CH4, ngã SOS và mất kết nối LoRa',
            importance: Importance.max,
            priority: Priority.high,
            category: AndroidNotificationCategory.alarm,
            playSound: true,
            enableVibration: true,
            visibility: NotificationVisibility.public,
          ),
          iOS: DarwinNotificationDetails(
            presentAlert: true,
            presentBadge: true,
            presentSound: true,
            interruptionLevel: InterruptionLevel.timeSensitive,
          ),
        ),
      );
    } catch (e) {
      if (kDebugMode) debugPrint('MineAlert showNotification: $e');
    }
  }
}
