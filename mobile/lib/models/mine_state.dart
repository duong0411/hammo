import 'dart:math';

import '../core/config.dart';

enum MineAlertLevel {
  ok,
  warming,
  warn,
  danger,
  offline,
}

class AlertLogEntry {
  final DateTime time;
  final MineAlertLevel level;
  final String title;
  final String detail;

  const AlertLogEntry({
    required this.time,
    required this.level,
    required this.title,
    required this.detail,
  });
}

class MineState {
  final String chipId;
  final bool mqttConnected;
  final bool deviceOnline; // tele/{chipId}/status == "online"
  final int? wearerId; // p.id từ LoRa HM#<id>|...
  final double coPpm;
  final double ch4Ppm;
  final bool fall;
  final bool warming;
  final double ax;
  final double ay;
  final double az;
  final double gx;
  final double gy;
  final double gz;
  final String statusLabel; // AN TOAN / CANH BAO KHI / NGUY HIEM KHI / NONG MAY / NGA / SOS
  final int packets;
  final DateTime? lastPacketAt;
  final bool hasData;
  final List<AlertLogEntry> alertHistory;

  const MineState({
    this.chipId = 'hammo',
    this.mqttConnected = false,
    this.deviceOnline = false,
    this.wearerId,
    this.coPpm = 0,
    this.ch4Ppm = 0,
    this.fall = false,
    this.warming = false,
    this.ax = 0,
    this.ay = 0,
    this.az = 0,
    this.gx = 0,
    this.gy = 0,
    this.gz = 0,
    this.statusLabel = 'CHỜ DỮ LIỆU',
    this.packets = 0,
    this.lastPacketAt,
    this.hasData = false,
    this.alertHistory = const [],
  });

  double get accelMag => sqrt(ax * ax + ay * ay + az * az);
  double get gyroMag => sqrt(gx * gx + gy * gy + gz * gz);

  bool get isStale {
    if (!hasData || lastPacketAt == null) return true;
    return DateTime.now().difference(lastPacketAt!).inSeconds >
        AppConfig.staleTimeoutSec;
  }

  int get secondsSinceLastPacket {
    if (lastPacketAt == null) return -1;
    return DateTime.now().difference(lastPacketAt!).inSeconds;
  }

  bool get coWarn => !warming && coPpm >= AppConfig.coWarnPpm;
  bool get coDanger => !warming && coPpm >= AppConfig.coDangerPpm;
  bool get ch4Warn => !warming && ch4Ppm >= AppConfig.ch4WarnPpm;
  bool get ch4Danger => !warming && ch4Ppm >= AppConfig.ch4DangerPpm;

  /// Đánh giá mức cảnh báo khớp evaluateAlerts() trong Receiver.ino
  MineAlertLevel get alertLevel {
    if (!mqttConnected || (!deviceOnline && isStale)) {
      return MineAlertLevel.offline;
    }
    if (!hasData || isStale) {
      return MineAlertLevel.offline;
    }
    if (fall) return MineAlertLevel.danger;
    if (warming) return MineAlertLevel.warming;
    if (coDanger || ch4Danger) return MineAlertLevel.danger;
    if (coWarn || ch4Warn) return MineAlertLevel.warn;
    return MineAlertLevel.ok;
  }

  String get alertHeadline {
    if (!mqttConnected) return 'MẤT KẾT NỐI MQTT';
    if (!hasData) return 'CHỜ GÓI TIN LORA';
    if (isStale) {
      return deviceOnline ? 'DỮ LIỆU TRỄ (> ${AppConfig.staleTimeoutSec}s)' : 'BỘ THU OFFLINE';
    }
    if (fall) return 'NGÃ / SOS — KIỂM TRA NGAY!';
    if (warming) return 'ĐANG NÓNG MÁY CẢM BIẾN KHÍ';
    if (coDanger && ch4Danger) return 'NGUY HIỂM: CO + CH4 VƯỢT NGƯỠNG!';
    if (coDanger) return 'NGUY HIỂM: NỒNG ĐỘ CO CAO!';
    if (ch4Danger) return 'NGUY HIỂM: NỒNG ĐỘ CH4 CAO!';
    if (coWarn && ch4Warn) return 'CẢNH BÁO: CO + CH4 TĂNG CAO';
    if (coWarn) return 'CẢNH BÁO: KHÍ CO TĂNG';
    if (ch4Warn) return 'CẢNH BÁO: KHÍ CH4 TĂNG';
    return 'AN TOÀN — THÔNG SỐ BÌNH THƯỜNG';
  }

  String get alertSubtitle {
    if (!mqttConnected) {
      return 'Đang kết nối lại broker ${AppConfig.mqttWss}';
    }
    if (!hasData) {
      return 'Đang lắng nghe tele/${chipId}_vitals/status';
    }
    if (isStale) {
      final sec = secondsSinceLastPacket;
      return sec >= 0
          ? 'Không nhận gói mới trong ${sec}s (ngưỡng ${AppConfig.staleTimeoutSec}s)'
          : 'Mất liên kết bộ phát LoRa';
    }
    if (fall) {
      return 'Phát hiện ngã từ đồng hồ #${wearerId ?? "---"} (|a|=${accelMag.toStringAsFixed(2)}g)';
    }
    if (warming) {
      return 'Cảm biến khí đang làm nóng — tạm ẩn cảnh báo ppm ảo';
    }
    return 'CO ${coPpm.toStringAsFixed(1)} ppm • CH4 ${ch4Ppm.toStringAsFixed(0)} ppm • Gói #$packets';
  }

  MineState copyWith({
    String? chipId,
    bool? mqttConnected,
    bool? deviceOnline,
    int? wearerId,
    double? coPpm,
    double? ch4Ppm,
    bool? fall,
    bool? warming,
    double? ax,
    double? ay,
    double? az,
    double? gx,
    double? gy,
    double? gz,
    String? statusLabel,
    int? packets,
    DateTime? lastPacketAt,
    bool? hasData,
    List<AlertLogEntry>? alertHistory,
  }) =>
      MineState(
        chipId: chipId ?? this.chipId,
        mqttConnected: mqttConnected ?? this.mqttConnected,
        deviceOnline: deviceOnline ?? this.deviceOnline,
        wearerId: wearerId ?? this.wearerId,
        coPpm: coPpm ?? this.coPpm,
        ch4Ppm: ch4Ppm ?? this.ch4Ppm,
        fall: fall ?? this.fall,
        warming: warming ?? this.warming,
        ax: ax ?? this.ax,
        ay: ay ?? this.ay,
        az: az ?? this.az,
        gx: gx ?? this.gx,
        gy: gy ?? this.gy,
        gz: gz ?? this.gz,
        statusLabel: statusLabel ?? this.statusLabel,
        packets: packets ?? this.packets,
        lastPacketAt: lastPacketAt ?? this.lastPacketAt,
        hasData: hasData ?? this.hasData,
        alertHistory: alertHistory ?? this.alertHistory,
      );
}
