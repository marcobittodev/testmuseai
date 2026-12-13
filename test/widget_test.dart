import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:knight_tv/app.dart';
import 'package:knight_tv/chess/chess.dart';
import 'package:knight_tv/models/models.dart';
import 'package:knight_tv/screens/play_screen.dart';
import 'package:knight_tv/screens/puzzle_screen.dart';
import 'package:knight_tv/screens/watch_screen.dart';
import 'package:knight_tv/services/auth_service.dart';
import 'package:knight_tv/services/lichess_api.dart';
import 'package:knight_tv/widgets/chess_board.dart';

import 'test_helpers.dart';

class FakeApi extends LichessApi {
  @override
  Future<List<TvChannel>> tvChannels() async => TvChannel.listFromJson({
    'rapid': {
      'user': {'name': 'Rapider'},
      'rating': 2500,
      'gameId': 'g1',
      'color': 'white',
    },
    'blitz': {
      'user': {'name': 'Blitzer'},
      'rating': 2900,
      'gameId': 'g2',
      'color': 'white',
    },
  });

  @override
  Stream<TvEvent> tvFeed(String channel) async* {
    yield const TvFeaturedEvent(
      gameId: 'g1',
      fen: ChessPosition.initialFen,
      orientation: Side.white,
      white: TvPlayer(name: 'Whitey', rating: 2700, seconds: 600),
      black: TvPlayer(name: 'Blacky', rating: 2600, seconds: 600),
    );
    yield const TvFenEvent(
      fen: 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1',
      lastMove: 'e2e4',
      whiteSeconds: 599,
      blackSeconds: 600,
    );
  }

  @override
  Future<PuzzleData> dailyPuzzle() async => const PuzzleData(
    id: 'testpuzzle',
    rating: 1200,
    themes: ['mateIn1'],
    solution: ['d1d8'],
    initialFen: '6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1',
  );

  @override
  Future<PuzzleData> nextPuzzle({String? token}) => dailyPuzzle();
}

class TwoMovePuzzleApi extends FakeApi {
  @override
  Future<PuzzleData> dailyPuzzle() async => const PuzzleData(
    id: 'twomove',
    rating: 1500,
    themes: [],
    solution: ['d1d8', 'a7a6', 'd8h4'],
    initialFen: '3r1bk1/p4ppp/8/8/8/8/5PPP/3Q2K1 w - - 0 1',
  );
}

class FailingApi extends LichessApi {
  @override
  Future<List<TvChannel>> tvChannels() async =>
      throw LichessApiException('offline');

  @override
  Future<PuzzleData> dailyPuzzle() async =>
      throw LichessApiException('offline');
}

void useTvSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(1920, 1080);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

AuthService fakeAuth(LichessApi api) =>
    AuthService(api: api, store: InMemoryTokenStore());

void main() {
  testWidgets('home shows three D-pad entries and navigates', (tester) async {
    useTvSurface(tester);
    final api = FakeApi();
    await tester.pumpWidget(KnightTvApp(api: api, auth: fakeAuth(api)));
    await tester.pump();

    expect(find.text('Knight TV'), findsOneWidget);
    expect(find.text('Guarda'), findsOneWidget);
    expect(find.text('Puzzle'), findsOneWidget);
    expect(find.text('Gioca'), findsOneWidget);

    // Guarda is autofocused; OK opens the watch screen.
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.text('Guarda Lichess TV'), findsOneWidget);
    expect(find.text('Whitey (2700)'), findsOneWidget);

    // Back returns home.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Knight TV'), findsOneWidget);
  });

  testWidgets('home arrow keys move focus to Puzzle', (tester) async {
    useTvSurface(tester);
    final api = FakeApi();
    await tester.pumpWidget(KnightTvApp(api: api, auth: fakeAuth(api)));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.text('Puzzle testpuzzle'), findsOneWidget);
  });

  testWidgets('watch screen shows channels, players and clocks', (
    tester,
  ) async {
    useTvSurface(tester);
    await tester.pumpWidget(MaterialApp(home: WatchScreen(api: FakeApi())));
    // Wait for the channel list + feed events to land, however many
    // frames that takes.
    await pumpUntilFound(tester, find.text('Whitey (2700)'));
    expect(find.textContaining('Rapid'), findsWidgets);
    expect(find.textContaining('Blitz'), findsWidgets);
    expect(find.text('Whitey (2700)'), findsOneWidget);
    expect(find.text('Blacky (2600)'), findsOneWidget);
    expect(find.textContaining('09:5'), findsWidgets);
  });

  testWidgets('watch screen falls back to demo channels offline', (
    tester,
  ) async {
    useTvSurface(tester);
    await tester.pumpWidget(MaterialApp(home: WatchScreen(api: FailingApi())));
    await pumpUntilFound(tester, find.textContaining('canali demo'));
    expect(find.textContaining('canali demo'), findsOneWidget);
  });

  testWidgets('chess board cursor, selection and move with D-pad', (
    tester,
  ) async {
    useTvSurface(tester);
    Move? played;
    var position = ChessPosition.initial();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => Center(
              child: SizedBox(
                width: 640,
                height: 640,
                child: ChessBoard(
                  position: position,
                  interactive: true,
                  autofocus: true,
                  onMove: (move) => setState(() {
                    played = move;
                    position = position.makeMove(move);
                  }),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    // Cursor starts on e2: OK selects the pawn.
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    // Up twice to e4, OK plays e2e4.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(played?.uci, 'e2e4');
    expect(position.pieceAt(parseSquare('e4'))?.type, PieceType.pawn);
  });

  testWidgets('puzzle screen solves with D-pad moves', (tester) async {
    useTvSurface(tester);
    final api = FakeApi();
    await tester.pumpWidget(
      MaterialApp(
        home: PuzzleScreen(api: api, auth: fakeAuth(api)),
      ),
    );
    await pumpUntilFound(tester, find.text('Puzzle testpuzzle'));
    expect(find.textContaining('Tocca a te'), findsOneWidget);

    // Board autofocused, cursor e2. Go to d1: left, down. Select rook.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    // Up to d8 (7 steps) and confirm: Rd8# solves.
    for (var i = 0; i < 7; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(find.textContaining('Puzzle risolto'), findsOneWidget);
  });

  testWidgets('puzzle opponent reply arrives after the reply delay', (
    tester,
  ) async {
    useTvSurface(tester);
    final api = TwoMovePuzzleApi();
    await tester.pumpWidget(
      MaterialApp(
        home: PuzzleScreen(api: api, auth: fakeAuth(api)),
      ),
    );
    await pumpUntilFound(tester, find.text('Puzzle twomove'));

    // Cursor e2 -> d1, select queen, up to d8, capture the rook.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    for (var i = 0; i < 7; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(find.textContaining('Risposta'), findsOneWidget);

    // Advance fake time by exactly the screen's opponent-reply delay:
    // this is the timer under test, not a guessed wait.
    await tester.pump(PuzzleScreen.opponentReplyDelay);
    await tester.pump();
    expect(find.textContaining('Tocca a te'), findsOneWidget);
  });

  testWidgets('puzzle screen shows demo puzzle offline', (tester) async {
    useTvSurface(tester);
    final api = FailingApi();
    await tester.pumpWidget(
      MaterialApp(
        home: PuzzleScreen(api: api, auth: fakeAuth(api)),
      ),
    );
    await pumpUntilFound(tester, find.text('Puzzle demo'));
  });

  testWidgets('play screen shows OAuth login with QR flow', (tester) async {
    useTvSurface(tester);
    final api = FakeApi();
    await tester.pumpWidget(
      MaterialApp(
        home: PlayScreen(api: api, auth: fakeAuth(api)),
      ),
    );
    await pumpUntilFound(tester, find.text('Accedi con Lichess'));
    expect(find.textContaining('board:play'), findsOneWidget);

    await tester.tap(find.text('Mostra QR code di accesso'));
    await tester.pump();
    expect(find.textContaining('Inquadra col telefono'), findsOneWidget);
  });
}
