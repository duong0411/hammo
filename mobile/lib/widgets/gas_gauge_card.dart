import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';

class GasGaugeCard extends StatelessWidget {
  final String label;
  final String formula;
  final double value;
  final int decimals;
  final double warnThreshold;
  final double dangerThreshold;
  final bool warming;
  final bool hasData;
  final IconData icon;

  const GasGaugeCard({
    super.key,
    required this.label,
    required this.formula,
    required this.value,
    required this.decimals,
    required this.warnThreshold,
    required this.dangerThreshold,
    required this.warming,
    required this.hasData,
    required this.icon,
  });

  Color _accentColor() {
    if (!hasData) return AppTheme.textMuted;
    if (warming) return AppTheme.cyan;
    if (value >= dangerThreshold) return AppTheme.danger;
    if (value >= warnThreshold) return AppTheme.warn;
    return AppTheme.safe;
  }

  String _statusBadge() {
    if (!hasData) return 'CHỜ';
    if (warming) return 'NÓNG MÁY';
    if (value >= dangerThreshold) return 'NGUY HIỂM';
    if (value >= warnThreshold) return 'CẢNH BÁO';
    return 'AN TOÀN';
  }

  @override
  Widget build(BuildContext context) {
    final accent = _accentColor();
    final maxScale = dangerThreshold * 1.25;
    final ratio = hasData ? (value / maxScale).clamp(0.0, 1.0) : 0.0;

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
                    color: accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, color: accent, size: 18),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        formula,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        label,
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppTheme.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: accent.withValues(alpha: 0.45)),
                  ),
                  child: Text(
                    _statusBadge(),
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: accent,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  hasData ? value.toStringAsFixed(decimals) : '--',
                  style: TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w800,
                    color: accent,
                  ),
                ),
                const SizedBox(width: 6),
                const Text(
                  'ppm',
                  style: TextStyle(
                    fontSize: 13,
                    color: AppTheme.textMuted,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: ratio,
                minHeight: 8,
                backgroundColor: AppTheme.surfaceAlt,
                valueColor: AlwaysStoppedAnimation<Color>(accent),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Warn: ${warnThreshold.toStringAsFixed(0)} ppm  •  Danger: ${dangerThreshold.toStringAsFixed(0)} ppm',
              style: const TextStyle(
                fontSize: 11,
                color: AppTheme.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
