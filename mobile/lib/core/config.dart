import 'package:shared_preferences/shared_preferences.dart';

class AppConfig {
  static const String defaultApiBase = String.fromEnvironment(
    'API_BASE',
    defaultValue: 'https://duynguyen.io.vn',
  );

  static const String defaultMqttHost = 'mqtt.duynguyen.io.vn';
  static const int defaultMqttPort = 443;
  static const String defaultMqttPath = '/mqtt';
  static const String defaultMqttWss = 'wss://mqtt.duynguyen.io.vn/mqtt';

  static const String defaultMqttUser = String.fromEnvironment(
    'MQTT_USER',
    defaultValue: '',
  );
  static const String defaultMqttPass = String.fromEnvironment(
    'MQTT_PASS',
    defaultValue: '',
  );

  /// Khớp #define CHIP_ID "hammo" trong Receiver.ino
  static const String defaultChipId = String.fromEnvironment(
    'CHIP_ID',
    defaultValue: 'hammo',
  );

  /// Ngưỡng cảnh báo khớp Receiver.ino
  static const double coWarnPpm = 25.0;
  static const double coDangerPpm = 50.0;
  static const double ch4WarnPpm = 5000.0;
  static const double ch4DangerPpm = 10000.0;
  static const int staleTimeoutSec = 15; // ALERT_LINK_TIMEOUT_MS = 15000

  static const _kApiBase = 'hammo_api_base';
  static const _kChipId = 'hammo_chip_id';
  static const _kMqttWss = 'hammo_mqtt_wss';
  static const _kMqttUser = 'hammo_mqtt_user';
  static const _kMqttPass = 'hammo_mqtt_pass';

  static String _apiBase = defaultApiBase;
  static String _chipId = defaultChipId;
  static String _mqttWss = defaultMqttWss;
  static String _mqttUser = defaultMqttUser;
  static String _mqttPass = defaultMqttPass;

  static String get apiBase => _apiBase;
  static String get chipId => _chipId;
  static String get mqttWss => _mqttWss;
  static String get mqttUser => _mqttUser;
  static String get mqttPass => _mqttPass;

  static int get mqttPort {
    final uri = Uri.tryParse(_mqttWss);
    if (uri != null && uri.hasPort) return uri.port;
    if (uri != null && uri.scheme == 'wss') return 443;
    if (uri != null && uri.scheme == 'ws') return 80;
    return defaultMqttPort;
  }

  static Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    final savedApi = p.getString(_kApiBase)?.trim();
    if (savedApi != null && savedApi.isNotEmpty) {
      _apiBase = _cleanUrl(savedApi);
    }
    final savedChip = p.getString(_kChipId)?.trim();
    if (savedChip != null && savedChip.isNotEmpty) {
      _chipId = savedChip;
    }
    final savedWss = p.getString(_kMqttWss)?.trim();
    if (savedWss != null && savedWss.isNotEmpty) {
      _mqttWss = savedWss;
    }
    _mqttUser = p.getString(_kMqttUser) ?? defaultMqttUser;
    _mqttPass = p.getString(_kMqttPass) ?? defaultMqttPass;
  }

  static Future<void> setApiBase(String url) async {
    final cleaned = _cleanUrl(url);
    if (cleaned.isEmpty) {
      throw ArgumentError('API URL không được để trống');
    }
    _apiBase = cleaned;
    final p = await SharedPreferences.getInstance();
    await p.setString(_kApiBase, cleaned);
  }

  static Future<void> setChipId(String id) async {
    final cleaned = id.trim();
    if (cleaned.isEmpty) {
      throw ArgumentError('Chip ID không được để trống');
    }
    _chipId = cleaned;
    final p = await SharedPreferences.getInstance();
    await p.setString(_kChipId, cleaned);
  }

  static Future<void> setMqttConfig({
    required String wssUrl,
    String username = '',
    String password = '',
  }) async {
    final cleaned = wssUrl.trim();
    if (cleaned.isEmpty) {
      throw ArgumentError('MQTT Broker URL không được để trống');
    }
    _mqttWss = cleaned;
    _mqttUser = username.trim();
    _mqttPass = password;
    final p = await SharedPreferences.getInstance();
    await p.setString(_kMqttWss, cleaned);
    await p.setString(_kMqttUser, _mqttUser);
    await p.setString(_kMqttPass, _mqttPass);
  }

  static String _cleanUrl(String raw) {
    var s = raw.trim();
    while (s.endsWith('/')) {
      s = s.substring(0, s.length - 1);
    }
    return s;
  }

  // Topics khớp Receiver.ino: tele/{CHIP_ID}/status & tele/{DEV_*}/status
  static String teleOnline([String? id]) => 'tele/${id ?? _chipId}/status';
  static String teleCo([String? id]) => 'tele/${id ?? _chipId}_co/status';
  static String teleCh4([String? id]) => 'tele/${id ?? _chipId}_ch4/status';
  static String teleFall([String? id]) => 'tele/${id ?? _chipId}_fall/status';
  static String teleStatus([String? id]) =>
      'tele/${id ?? _chipId}_status/status';
  static String teleWarming([String? id]) =>
      'tele/${id ?? _chipId}_warming/status';
  static String teleAccel([String? id]) =>
      'tele/${id ?? _chipId}_accel/status';
  static String teleGyro([String? id]) => 'tele/${id ?? _chipId}_gyro/status';
  static String teleVitals([String? id]) =>
      'tele/${id ?? _chipId}_vitals/status';

  static List<String> allTopics([String? id]) => [
        teleOnline(id),
        teleVitals(id),
        teleCo(id),
        teleCh4(id),
        teleFall(id),
        teleStatus(id),
        teleWarming(id),
        teleAccel(id),
        teleGyro(id),
      ];
}
