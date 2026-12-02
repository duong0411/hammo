import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../core/config.dart';
import '../core/theme/app_theme.dart';
import '../models/mine_state.dart';
import '../services/mqtt_service.dart';
import '../widgets/gas_gauge_card.dart';
import '../widgets/mpu_card.dart';
import 'settings_screen.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<MqttService>().connect();
    });
  }

  Color _levelColor(MineAlertLevel level) {
    switch (level) {
      case MineAlertLevel.ok:
        return AppTheme.safe;
      case MineAlertLevel.warming:
        return AppTheme.cyan;
      case MineAlertLevel.warn:
        return AppTheme.warn;
      case MineAlertLevel.danger:
        return AppTheme.danger;
      case MineAlertLevel.offline:
        return AppTheme.textMuted;
    }
  }

  IconData _levelIcon(MineAlertLevel level) {
    switch (level) {
      case MineAlertLevel.ok:
        return Icons.verified_user_rounded;
      case MineAlertLevel.warming:
        return Icons.thermostat_rounded;
      case MineAlertLevel.warn:
        return Icons.warning_amber_rounded;
      case MineAlertLevel.danger:
        return Icons.dangerous_rounded;
      case MineAlertLevel.offline:
        return Icons.wifi_off_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final mqtt = context.watch<MqttService>();
    final s = mqtt.state;
    final level = s.alertLevel;
    final accent = _levelColor(level);

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: AppTheme.amber.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(
                Icons.engineering_rounded,
                color: AppTheme.amber,
                size: 20,
              ),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'HamMo Monitor',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
                Text(
                  'Chip: ${s.chipId} • ID: ${s.wearerId?.toString() ?? "---"}',
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppTheme.textMuted,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Kết nối lại MQTT',
            onPressed: mqtt.connecting ? null : () => mqtt.reconnect(),
            icon: mqtt.connecting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(
                    s.mqttConnected
                        ? Icons.cloud_done_rounded
                        : Icons.cloud_off_rounded,
                    color: s.mqttConnected ? AppTheme.safe : AppTheme.danger,
                  ),
          ),
          IconButton(
            tooltip: 'Cài đặt',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const SettingsScreen()),
            ),
            icon: const Icon(Icons.tune_rounded),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => mqtt.reconnect(),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          children: [
            // Hero Alert / Wearer Status Banner
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    accent.withValues(alpha: 0.22),
                    AppTheme.surface,
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: accent.withValues(alpha: 0.55),
                  width: level == MineAlertLevel.danger ? 1.8 : 1.1,
                ),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.18),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(_levelIcon(level), color: accent, size: 30),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              'TRẠNG THÁI: ${s.statusLabel}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.8,
                                color: accent,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          s.alertHeadline,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          s.alertSubtitle,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppTheme.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            if (mqtt.error != null) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.danger.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                  border:
                      Border.all(color: AppTheme.danger.withValues(alpha: 0.4)),
                ),
                child: Text(
                  mqtt.error!,
                  style: const TextStyle(color: AppTheme.danger, fontSize: 12),
                ),
              ),
            ],

            const SizedBox(height: 14),

            // Gas Gauges: CO & CH4
            Row(
              children: [
                Expanded(
                  child: GasGaugeCard(
                    label: 'Khí CO',
                    formula: 'CO',
                    value: s.coPpm,
                    decimals: 1,
                    warnThreshold: AppConfig.coWarnPpm,
                    dangerThreshold: AppConfig.coDangerPpm,
                    warming: s.warming,
                    hasData: s.hasData,
                    icon: Icons.air_rounded,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: GasGaugeCard(
                    label: 'Khí Mêtan',
                    formula: 'CH4',
                    value: s.ch4Ppm,
                    decimals: 0,
                    warnThreshold: AppConfig.ch4WarnPpm,
                    dangerThreshold: AppConfig.ch4DangerPpm,
                    warming: s.warming,
                    hasData: s.hasData,
                    icon: Icons.local_fire_department_rounded,
                  ),
                ),
              ],
            ),

            const SizedBox(height: 12),

            // MPU6050 6-axis + Fall Card
            MpuCard(state: s),

            const SizedBox(height: 12),

            // Link / Telemetry Summary
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'THÔNG TIN LIÊN KẾT LORA & MQTT',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.8,
                        color: AppTheme.amber,
                      ),
                    ),
                    const SizedBox(height: 12),
                    _InfoRow(
                      label: 'Broker WSS',
                      value: AppConfig.mqttWss,
                    ),
                    _InfoRow(
                      label: 'Trạng thái bộ thu',
                      value: s.deviceOnline ? 'ONLINE' : 'OFFLINE',
                      valueColor:
                          s.deviceOnline ? AppTheme.safe : AppTheme.danger,
                    ),
                    _InfoRow(
                      label: 'Nóng máy cảm biến',
                      value: s.warming ? 'ĐANG LÀM NÓNG' : 'SẴN SÀNG',
                      valueColor:
                          s.warming ? AppTheme.cyan : AppTheme.safe,
                    ),
                    _InfoRow(
                      label: 'Số gói LoRa nhận',
                      value: '#${s.packets}',
                    ),
                    _InfoRow(
                      label: 'Cập nhật cuối',
                      value: s.lastPacketAt == null
                          ? 'Chưa có'
                          : '${DateFormat('HH:mm:ss').format(s.lastPacketAt!)} (${s.secondsSinceLastPacket}s trước)',
                      valueColor: s.isStale && s.hasData
                          ? AppTheme.warn
                          : AppTheme.textPrimary,
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 12),

            // Alert History
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'NHẬT KÝ CẢNH BÁO',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                            color: AppTheme.amber,
                          ),
                        ),
                        Text(
                          '${s.alertHistory.length} sự kiện',
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppTheme.textMuted,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (s.alertHistory.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Text(
                          'Chưa ghi nhận cảnh báo nào trong phiên này.',
                          style: TextStyle(
                            fontSize: 13,
                            color: AppTheme.textMuted,
                          ),
                        ),
                      )
                    else
                      for (final item in s.alertHistory.take(10))
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                _levelIcon(item.level),
                                size: 16,
                                color: _levelColor(item.level),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      item.title,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: _levelColor(item.level),
                                      ),
                                    ),
                                    Text(
                                      item.detail,
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: AppTheme.textMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Text(
                                DateFormat('HH:mm:ss').format(item.time),
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: AppTheme.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;

  const _InfoRow({
    required this.label,
    required this.value,
    this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 13, color: AppTheme.textMuted),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: valueColor ?? AppTheme.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
