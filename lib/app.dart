import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'screens/home_screen.dart';
import 'services/auth_service.dart';
import 'services/lichess_api.dart';

class KnightTvApp extends StatelessWidget {
  KnightTvApp({super.key, LichessApi? api, AuthService? auth})
    : api = api ?? LichessApi(),
      auth =
          auth ??
          AuthService(api: api ?? LichessApi(), store: SecureTokenStore());

  final LichessApi api;
  final AuthService auth;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Knight TV',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF7A4A21),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFF161512),
      ),
      home: HomeScreen(api: api, auth: auth),
    );
  }
}

/// TV apps are landscape-only.
Future<void> configureTvOrientation() async {
  await SystemChrome.setPreferredOrientations(const [
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
}
