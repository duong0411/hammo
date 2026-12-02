import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';

import '../core/alerts/mine_alert.dart';
import '../core/config.dart';
import '../models/mine_state.dart';

class MqttService extends ChangeNotifier {
  MqttServerClient? _client;
  MineState _state = MineState(chipId: AppConfig.chipId);
  String? _error;
  bool _connecting = false;
  Timer? _watchdog;
  MineAlertLevel? _lastLoggedLevel;

  MineState get state => _state;
  String? get error => _error;
  bool get connecting => _connecting;
  bool get isConnected =>
      _client?.connectionStatus?.state == MqttConnectionState.connected;

  Future<void> connect() async {
    if (_connecting || isConnected) return;
    _connecting = true;
    _error = null;
    _state = _state.copyWith(chipId: AppConfig.chipId);
    notifyListeners();

    final clientId =
        'hm${DateTime.now().millisecondsSinceEpoch % 100000000}'
        '${Random().nextInt(900) + 100}';

    // wss URL + secure=false (TLS xử lý trong WebSocket) — khớp Receiver.ino & smart_farm
    final client = MqttServerClient.withPort(
      AppConfig.mqttWss,
      clientId,
      AppConfig.mqttPort,
    );
    client.useWebSocket = true;
    client.secure = false;
    client.websocketProtocols = MqttClientConstants.protocolsSingleDefault;
    client.setProtocolV311();
    client.logging(on: kDebugMode);
    client.keepAlivePeriod = 30;
    client.connectTimeoutPeriod = 15000;
    client.autoReconnect = true;
    client.resubscribeOnAutoReconnect = true;
    client.onConnected = _onConnected;
    client.onDisconnected = _onDisconnected;
    client.onAutoReconnect = () {
      _connecting = true;
      notifyListeners();
    };
    client.onAutoReconnected = () {
      _onConnected();
      _subscribeAll();
    };

    final connMsg = MqttConnectMessage()
        .withClientIdentifier(clientId)
        .startClean()
        .withWillTopic('tele/hammoapp/status')
        .withWillMessage('offline')
        .withWillQos(MqttQos.atMostOnce);
    client.connectionMessage = connMsg;

    _client = client;

    try {
      final user = AppConfig.mqttUser.trim();
      final pass = AppConfig.mqttPass;
      if (user.isNotEmpty) {
        await client
            .connect(user, pass)
            .timeout(const Duration(seconds: 15));
      } else {
        await client.connect().timeout(const Duration(seconds: 15));
      }
      if (client.connectionStatus?.state != MqttConnectionState.connected) {
        throw Exception(
          client.connectionStatus?.returnCode.toString() ?? 'CONNACK missing',
        );
      }
      _subscribeAll();
      client.updates?.listen(_onMessages);
      _startWatchdog();
      _error = null;
      _state = _state.copyWith(mqttConnected: true, chipId: AppConfig.chipId);
    } catch (e) {
      _error = 'Lỗi kết nối MQTT: $e';
      if (kDebugMode) debugPrint(_error);
      try {
        client.disconnect();
      } catch (_) {}
      _client = null;
      _state = _state.copyWith(mqttConnected: false);
    } finally {
      _connecting = false;
      notifyListeners();
    }
  }

  Future<void> reconnect() async {
    await disconnect();
    await Future<void>.delayed(const Duration(milliseconds: 250));
    await connect();
  }

  Future<void> disconnect() async {
    _watchdog?.cancel();
    _watchdog = null;
    try {
      _client?.disconnect();
    } catch (_) {}
    _client = null;
    _state = MineState(chipId: AppConfig.chipId, mqttConnected: false);
    notifyListeners();
  }

  void _startWatchdog() {
    _watchdog?.cancel();
    _watchdog = Timer.periodic(const Duration(seconds: 2), (_) {
      _recordAndNotifyIfNeeded();
      notifyListeners();
    });
  }

  void _onConnected() {
    _connecting = false;
    _error = null;
    _state = _state.copyWith(mqttConnected: true);
    notifyListeners();
  }

  void _onDisconnected() {
    _state = _state.copyWith(mqttConnected: false);
    notifyListeners();
  }

  void _subscribeAll() {
    final c = _client;
    if (c == null) return;
    for (final topic in AppConfig.allTopics(AppConfig.chipId)) {
      c.subscribe(topic, MqttQos.atMostOnce);
    }
  }

  void _onMessages(List<MqttReceivedMessage<MqttMessage>> events) {
    for (final ev in events) {
      final msg = ev.payload as MqttPublishMessage;
      final payload =
          MqttPublishPayload.bytesToStringAsString(msg.payload.message);
      _applyMessage(ev.topic, payload);
    }
    _recordAndNotifyIfNeeded();
    notifyListeners();
  }

  void _applyMessage(String topic, String payload) {
    final chip = AppConfig.chipId;
    final now = DateTime.now();

    if (topic == AppConfig.teleOnline(chip)) {
      final online = payload.trim().toLowerCase() == 'online';
      _state = _state.copyWith(deviceOnline: online, mqttConnected: true);
      return;
    }

    Map<String, dynamic>? json;
    try {
      if (payload.trim().startsWith('{')) {
        json = jsonDecode(payload) as Map<String, dynamic>;
      }
    } catch (_) {}

    if (json == null) return;

    if (topic == AppConfig.teleVitals(chip)) {
      _state = _state.copyWith(
        mqttConnected: true,
        deviceOnline: true,
        hasData: true,
        lastPacketAt: now,
        wearerId: (json['id'] as num?)?.toInt() ?? _state.wearerId,
        coPpm: (json['co'] as num?)?.toDouble() ?? _state.coPpm,
        ch4Ppm: (json['ch4'] as num?)?.toDouble() ?? _state.ch4Ppm,
        fall: _asBool(json['fall'], _state.fall),
        warming: _asBool(json['warming'], _state.warming),
        ax: (json['ax'] as num?)?.toDouble() ?? _state.ax,
        ay: (json['ay'] as num?)?.toDouble() ?? _state.ay,
        az: (json['az'] as num?)?.toDouble() ?? _state.az,
        statusLabel: json['status']?.toString() ?? _state.statusLabel,
        packets: (json['packets'] as num?)?.toInt() ?? _state.packets,
      );
      return;
    }

    if (topic == AppConfig.teleCo(chip)) {
      _state = _state.copyWith(
        hasData: true,
        deviceOnline: true,
        lastPacketAt: now,
        coPpm: (json['value'] as num?)?.toDouble() ?? _state.coPpm,
      );
    } else if (topic == AppConfig.teleCh4(chip)) {
      _state = _state.copyWith(
        hasData: true,
        deviceOnline: true,
        lastPacketAt: now,
        ch4Ppm: (json['value'] as num?)?.toDouble() ?? _state.ch4Ppm,
      );
    } else if (topic == AppConfig.teleFall(chip)) {
      _state = _state.copyWith(
        hasData: true,
        deviceOnline: true,
        lastPacketAt: now,
        fall: _asBool(json['value'], _state.fall),
      );
    } else if (topic == AppConfig.teleWarming(chip)) {
      _state = _state.copyWith(
        hasData: true,
        deviceOnline: true,
        lastPacketAt: now,
        warming: _asBool(json['value'], _state.warming),
      );
    } else if (topic == AppConfig.teleStatus(chip)) {
      _state = _state.copyWith(
        hasData: true,
        deviceOnline: true,
        lastPacketAt: now,
        statusLabel: json['value']?.toString() ?? _state.statusLabel,
      );
    } else if (topic == AppConfig.teleAccel(chip)) {
      final parts = (json['value']?.toString() ?? '').split(',');
      if (parts.length == 3) {
        _state = _state.copyWith(
          hasData: true,
          deviceOnline: true,
          lastPacketAt: now,
          ax: double.tryParse(parts[0].trim()) ?? _state.ax,
          ay: double.tryParse(parts[1].trim()) ?? _state.ay,
          az: double.tryParse(parts[2].trim()) ?? _state.az,
        );
      }
    } else if (topic == AppConfig.teleGyro(chip)) {
      final parts = (json['value']?.toString() ?? '').split(',');
      if (parts.length == 3) {
        _state = _state.copyWith(
          hasData: true,
          deviceOnline: true,
          lastPacketAt: now,
          gx: double.tryParse(parts[0].trim()) ?? _state.gx,
          gy: double.tryParse(parts[1].trim()) ?? _state.gy,
          gz: double.tryParse(parts[2].trim()) ?? _state.gz,
        );
      }
    }
  }

  void _recordAndNotifyIfNeeded() {
    final level = _state.alertLevel;
    if (level != _lastLoggedLevel &&
        (level == MineAlertLevel.danger ||
            level == MineAlertLevel.warn ||
            (level == MineAlertLevel.offline && _state.hasData))) {
      final next = [
        AlertLogEntry(
          time: DateTime.now(),
          level: level,
          title: _state.alertHeadline,
          detail: _state.alertSubtitle,
        ),
        ..._state.alertHistory,
      ].take(30).toList();
      _state = _state.copyWith(alertHistory: next);
    }
    _lastLoggedLevel = level;
    unawaited(MineAlert.instance.evaluateAndNotify(_state));
  }

  static bool _asBool(dynamic v, bool fallback) {
    if (v == null) return fallback;
    if (v is bool) return v;
    if (v is num) return v != 0;
    final s = v.toString().trim().toLowerCase();
    return s == '1' || s == 'true' || s == 'yes';
  }

  @override
  void dispose() {
    _watchdog?.cancel();
    try {
      _client?.disconnect();
    } catch (_) {}
    super.dispose();
  }
}
