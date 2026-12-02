import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'core/alerts/mine_alert.dart';
import 'core/config.dart';
import 'core/theme/app_theme.dart';
import 'screens/dashboard_screen.dart';
import 'screens/login_screen.dart';
import 'services/auth_service.dart';
import 'services/mqtt_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppConfig.load();
  await MineAlert.instance.init();

  final auth = AuthService();
  await auth.loadSession();

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthService>.value(value: auth),
        ChangeNotifierProvider<MqttService>(create: (_) => MqttService()),
      ],
      child: const HamMoApp(),
    ),
  );
}

class HamMoApp extends StatefulWidget {
  const HamMoApp({super.key});

  @override
  State<HamMoApp> createState() => _HamMoAppState();
}

class _HamMoAppState extends State<HamMoApp> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      MineAlert.instance.requestPermission();
    });
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthService>();
    return MaterialApp(
      title: 'HamMo Safety',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark(),
      home: auth.isLoggedIn ? const DashboardScreen() : const LoginScreen(),
    );
  }
}
