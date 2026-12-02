import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../models/mine_state.dart';

class MpuCard extends StatelessWidget {
  final MineState state;

  const MpuCard({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final fallColor = !state.hasData
        ? AppTheme.textMuted
        : (state.fall ? AppTheme.danger : AppTheme.safe);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.cyan.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.sensors_rounded,
                    color: AppTheme.cyan,
                    size: 18,
                  ),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'MPU6050 — Gia tốc & Con quay',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        'tele/hammo_accel & tele/hammo_gyro',
                        style: TextStyle(
                          fontSize: 11,
                          color: AppTheme.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: fallColor.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: fallColor.withValues(alpha: 0.5)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        state.fall
                            ? Icons.warning_amber_rounded
                            : Icons.verified_user_rounded,
                        size: 14,
                        color: fallColor,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        !state.hasData
                            ? 'FALL: --'
                            : (state.fall ? 'NGÃ / SOS' : 'FALL: OK'),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: fallColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: _AxisColumn(
                    title: 'GIA TỐC (g)',
                    color: AppTheme.amber,
                    items: [
                      ('Ax', state.hasData ? state.ax.toStringAsFixed(2) : '--'),
                      ('Ay', state.hasData ? state.ay.toStringAsFixed(2) : '--'),
                      ('Az', state.hasData ? state.az.toStringAsFixed(2) : '--'),
                      (
                        '|a|',
                        state.hasData
                            ? state.accelMag.toStringAsFixed(2)
                            : '--'
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _AxisColumn(
                    title: 'CON QUAY (°/s)',
                    color: AppTheme.cyan,
                    items: [
                      ('Gx', state.hasData ? state.gx.toStringAsFixed(1) : '--'),
                      ('Gy', state.hasData ? state.gy.toStringAsFixed(1) : '--'),
                      ('Gz', state.hasData ? state.gz.toStringAsFixed(1) : '--'),
                      (
                        '|g|',
                        state.hasData
                            ? state.gyroMag.toStringAsFixed(1)
                            : '--'
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _AxisColumn extends StatelessWidget {
  final String title;
  final Color color;
  final List<(String, String)> items;

  const _AxisColumn({
    required this.title,
    required this.color,
    required this.items,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.surfaceAlt,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w800,
              color: color,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 8),
          for (final (k, v) in items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    k,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppTheme.textMuted,
                    ),
                  ),
                  Text(
                    v,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
