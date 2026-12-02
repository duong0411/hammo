import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:hammo_app/main.dart';
import 'package:hammo_app/models/mine_state.dart';
import 'package:hammo_app/services/auth_service.dart';
import 'package:hammo_app/services/mqtt_service.dart';

void main() {
  test('MineState alert thresholds match Receiver.ino', () {
    final now = DateTime.now();

    final safe = MineState(
      mqttConnected: true,
      deviceOnline: true,
      hasData: true,
      lastPacketAt: now,
      coPpm: 10.0,
      ch4Ppm: 800,
    );
    expect(safe.alertLevel, MineAlertLevel.ok);

    final warnCo = safe.copyWith(coPpm: 25.0);
    expect(warnCo.alertLevel, MineAlertLevel.warn);

    final dangerCh4 = safe.copyWith(ch4Ppm: 10000);
    expect(dangerCh4.alertLevel, MineAlertLevel.danger);

    final fallDanger = safe.copyWith(fall: true);
    expect(fallDanger.alertLevel, MineAlertLevel.danger);

    final warmingSuppressed = safe.copyWith(
      warming: true,
      coPpm: 80.0,
      ch4Ppm: 12000,
    );
    expect(warmingSuppressed.alertLevel, MineAlertLevel.warming);

    final stale = safe.copyWith(
      lastPacketAt: now.subtract(const Duration(seconds: 20)),
    );
    expect(stale.isStale, isTrue);
    expect(stale.alertLevel, MineAlertLevel.offline);
  });

  testWidgets('HamMoApp renders LoginScreen when logged out', (tester) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthService>(create: (_) => AuthService()),
          ChangeNotifierProvider<MqttService>(create: (_) => MqttService()),
        ],
        child: const HamMoApp(),
      ),
    );
    await tester.pump();
    expect(find.text('HAMMO SAFETY'), findsOneWidget);
    expect(find.byType(ElevatedButton), findsOneWidget);
  });
}
