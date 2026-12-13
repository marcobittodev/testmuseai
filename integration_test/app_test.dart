import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:knight_tv/app.dart';
import 'package:knight_tv/services/auth_service.dart';
import 'package:knight_tv/services/lichess_api.dart';

import '../test/test_helpers.dart';

/// On-device smoke test. Run with a Fire TV / Android TV connected:
///   flutter test integration_test/app_test.dart -d DEVICE_ID
/// It uses the real Lichess API for the Watch screen, so it needs network.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('home -> watch -> back -> puzzle', (tester) async {
    final api = LichessApi();
    final auth = AuthService(api: api, store: InMemoryTokenStore());
    await tester.pumpWidget(KnightTvApp(api: api, auth: auth));
    await tester.pumpAndSettle();

    expect(find.text('Knight TV'), findsOneWidget);
    expect(find.text('Guarda'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    // Real device + real network: poll until the screen is up (the helper
    // returns as soon as it is), with a bounded number of frames.
    await pumpUntilFound(
      tester,
      find.text('Guarda Lichess TV'),
      maxFrames: 100,
      frameInterval: const Duration(milliseconds: 100),
    );

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await pumpUntilFound(
      tester,
      find.textContaining('Rating'),
      maxFrames: 100,
      frameInterval: const Duration(milliseconds: 100),
    );
  });
}
