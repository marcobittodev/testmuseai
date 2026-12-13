import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:knight_tv/chess/chess.dart';
import 'package:knight_tv/models/models.dart';
import 'package:knight_tv/screens/play_screen.dart';
import 'package:knight_tv/services/auth_service.dart';
import 'package:knight_tv/services/lichess_api.dart';

import 'test_helpers.dart';

class FakePlayApi extends LichessApi {
  final events = StreamController<IncomingEvent>.broadcast();
  final gameEvents = StreamController<Map<String, dynamic>>.broadcast();
  final moves = <String>[];
  bool resigned = false;
  bool drawOffered = false;
  bool seekCreated = false;

  @override
  Future<AccountInfo> account(String token) async =>
      const AccountInfo(id: 'marco', username: 'Marco');

  @override
  Stream<IncomingEvent> incomingEvents(String token) => events.stream;

  @override
  Stream<void> createSeek({
    required String token,
    required int timeMinutes,
    required int incrementSeconds,
    bool rated = false,
    String color = 'random',
  }) {
    seekCreated = true;
    expect(timeMinutes, 10);
    return const Stream.empty();
  }

  @override
  Stream<Map<String, dynamic>> boardGameStream(String token, String gameId) =>
      gameEvents.stream;

  @override
  Future<void> boardMove(String token, String gameId, String uci) async {
    moves.add(uci);
  }

  @override
  Future<void> boardResign(String token, String gameId) async {
    resigned = true;
  }

  @override
  Future<void> boardAbort(String token, String gameId) async {
    resigned = true;
  }

  @override
  Future<void> boardDraw(
    String token,
    String gameId, {
    required bool accept,
  }) async {
    drawOffered = accept;
  }
}

void main() {
  testWidgets('lobby, seek, game start, move and resign', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final api = FakePlayApi();
    final store = InMemoryTokenStore();
    await store.write('tok');
    final auth = AuthService(api: api, store: store);

    await tester.pumpWidget(
      MaterialApp(
        home: PlayScreen(api: api, auth: auth),
      ),
    );
    await pumpUntilFound(tester, find.text('Ciao, Marco'));
    expect(find.textContaining('Rapid 10+0'), findsWidgets);
    expect(find.textContaining('Partita rated'), findsOneWidget);

    await tester.tap(find.textContaining('Cerca partita'));
    await tester.pump();
    expect(api.seekCreated, isTrue);

    // Lichess pairs us: gameStart arrives on the event stream.
    api.events.add(const GameStartEvent(gameId: 'g1', color: Side.white));
    await tester.pump();
    api.gameEvents.add({
      'type': 'gameFull',
      'id': 'g1',
      'rated': true,
      'speed': 'rapid',
      'initialFen': ChessPosition.initialFen,
      'white': {
        'user': {'name': 'Marco'},
        'rating': 1800,
      },
      'black': {
        'user': {'name': 'Opponent'},
        'rating': 1700,
      },
      'state': {
        'type': 'gameState',
        'moves': '',
        'wtime': 600000,
        'btime': 600000,
        'status': 'started',
      },
    });
    await pumpUntilFound(tester, find.text('Tocca a te'));
    expect(find.textContaining('Opponent'), findsOneWidget);

    // Play e2e4 with the D-pad (board is autofocused, cursor on e2).
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(api.moves, ['e2e4']);

    // Opponent replies, then we offer a draw and resign via buttons.
    api.gameEvents.add({
      'type': 'gameState',
      'moves': 'e2e4 e7e5',
      'wtime': 598000,
      'btime': 599000,
      'status': 'started',
    });
    await tester.pump();
    await tester.tap(find.text('Proponi patta'));
    await tester.pump();
    expect(api.drawOffered, isTrue);

    await tester.tap(find.text('Abbandona'));
    await tester.pump();
    expect(api.resigned, isTrue);

    api.gameEvents.add({
      'type': 'gameState',
      'moves': 'e2e4 e7e5',
      'wtime': 598000,
      'btime': 599000,
      'status': 'resign',
      'winner': 'black',
    });
    // The gameState stream event is delivered asynchronously; wait for
    // the finished state to actually render instead of guessing a delay.
    await pumpUntilFound(tester, find.textContaining('Partita finita'));
    expect(find.text('Nuova partita'), findsOneWidget);
  });
}
