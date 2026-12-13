import 'package:flutter/widgets.dart';

import 'app.dart';
import 'services/auth_service.dart';
import 'services/lichess_api.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await configureTvOrientation();
  final api = LichessApi();
  final auth = AuthService(api: api, store: SecureTokenStore());
  runApp(KnightTvApp(api: api, auth: auth));
}
