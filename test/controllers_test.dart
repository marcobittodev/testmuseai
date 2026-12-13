import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:knight_tv/chess/chess.dart';
import 'package:knight_tv/models/models.dart';
import 'package:knight_tv/services/lichess_api.dart';
import 'package:knight_tv/state/controllers.dart';

void main() {
  group('formatClock', () {
    test('formats minutes, hours and tenths', () {
      expect(formatClock(const Duration(minutes: 10)), '10:00');
      expect(formatClock(const Duration(minutes: 9, seconds: 5)), '09:05');
      expect(
        formatClock(const Duration(hours: 1, minutes: 2, seconds: 3)),
        '1:02:03',
      );
      expect(
        formatClock(const Duration(seconds: 9, milliseconds: 500)),
        '00:09.5',
      );
      expect(formatClock(const Duration(seconds: -5)), '00:00');
    });
  });

  group('ClockState', () {
    test('counts down only the side to move', () {
      final start = DateTime(2026, 12, 13, 12);
      final clock = ClockState(
        white: const Duration(minutes: 10),
        black: const Duration(minutes: 10),
        turn: Side.white,
        updatedAt: start,
      );
      final later = start.add(const Duration(seconds: 30));
      expect(clock.whiteAt(later), const Duration(minutes: 9, seconds: 30));
      expect(clock.blackAt(later), const Duration(minutes: 10));
    });

    test('stopped clock does not move and never goes negative', () {
      final start = DateTime(2026, 12, 13, 12);
      final clock = ClockState(
        white: const Duration(seconds: 5),
        black: const Duration(seconds: 5),
        turn: Side.white,
        updatedAt: start,
        running: false,
      );
      expect(
        clock.whiteAt(start.add(const Duration(minutes: 1))),
        const Duration(seconds: 5),
      );
      final running = clock.copyWith(running: true);
      expect(
        running.whiteAt(start.add(const Duration(minutes: 1))),
        Duration.zero,
      );
    });
  });

  group('reconnectDelay', () {
    test('backs off exponentially with a cap', () {
      expect(reconnectDelay(0), const Duration(seconds: 2));
      expect(reconnectDelay(1), const Duration(seconds: 4));
      expect(reconnectDelay(3), const Duration(seconds: 16));
      expect(reconnectDelay(10), const Duration(seconds: 60));
      expect(reconnectDelay(0, rateLimited: true), const Duration(seconds: 60));
    });
  });

  group('WatchState', () {
    test('featured then fen events update board and clocks', () {
      var state = const WatchState(channel: 'rapid');
      state = state.applyEvent(
        const TvFeaturedEvent(
          gameId: 'g1',
          fen: ChessPosition.initialFen,
          orientation: Side.white,
          white: TvPlayer(name: 'W', rating: 2700, seconds: 600),
          black: TvPlayer(name: 'B', rating: 2600, seconds: 600),
        ),
      );
      expect(state.white?.name, 'W');
      expect(state.loading, isFalse);
      expect(state.clock?.turn, Side.white);

      state = state.applyEvent(
        const TvFenEvent(
          fen: 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1',
          lastMove: 'e2e4',
          whiteSeconds: 599,
          blackSeconds: 600,
        ),
      );
      expect(state.lastMove, 'e2e4');
      expect(state.position.turn, Side.black);
      expect(state.clock?.white, const Duration(seconds: 599));

      // A new featured game replaces the previous one.
      state = state.applyEvent(
        const TvFeaturedEvent(
          gameId: 'g2',
          fen: ChessPosition.initialFen,
          orientation: Side.black,
          white: TvPlayer(name: 'W2', seconds: 180),
          black: TvPlayer(name: 'B2', seconds: 180),
        ),
      );
      expect(state.gameId, 'g2');
      expect(state.lastMove, isNull);
      expect(state.orientation, Side.black);
    });
  });

  group('PuzzleController', () {
    PuzzleData mateInTwo() => const PuzzleData(
      id: 'test',
      rating: 1500,
      themes: ['mateIn2'],
      // Qh5+ g6 Qxe5# style line from a constructed position:
      // White queen takes rook with check, king moves, queen mates.
      solution: ['d1d8', 'a7a6', 'd8h4'],
      initialFen: '3r1bk1/p4ppp/8/8/8/8/5PPP/3Q2K1 w - - 0 1',
    );

    test('wrong move is rejected and counted', () {
      final controller = PuzzleController(mateInTwo());
      final accepted = controller.tryMove(Move.parseUci('d1d2'));
      expect(accepted, isFalse);
      expect(controller.status, PuzzleStatus.wrong);
      expect(controller.mistakes, 1);
      expect(controller.position.turn, Side.white);
    });

    test('correct line with automatic opponent reply solves', () {
      final controller = PuzzleController(mateInTwo());
      expect(controller.tryMove(Move.parseUci('d1d8')), isTrue);
      expect(controller.isPlayerTurn, isFalse);
      expect(controller.playOpponentReply(), isTrue);
      expect(controller.isPlayerTurn, isTrue);
      expect(controller.tryMove(Move.parseUci('d8h4')), isTrue);
      expect(controller.status, PuzzleStatus.solved);
    });

    test('checkmate alternative to the solution is accepted', () {
      const puzzle = PuzzleData(
        id: 'mate',
        rating: 1000,
        themes: [],
        solution: ['d1d8'],
        initialFen: '6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1',
      );
      final controller = PuzzleController(puzzle);
      expect(controller.tryMove(Move.parseUci('d1d8')), isTrue);
      expect(controller.status, PuzzleStatus.solved);
    });

    test('reset and show solution', () {
      final controller = PuzzleController(mateInTwo());
      controller.tryMove(Move.parseUci('d1d2'));
      controller.reset();
      expect(controller.mistakes, 0);
      expect(controller.status, PuzzleStatus.playing);
      controller.showSolution();
      expect(controller.status, PuzzleStatus.showingSolution);
      expect(
        controller.position.pieceAt(parseSquare('h4'))?.type,
        PieceType.queen,
      );
    });

    test('promotion puzzle move', () {
      const puzzle = PuzzleData(
        id: 'promo',
        rating: 1200,
        themes: [],
        solution: ['a7a8q'],
        initialFen: '8/P7/8/8/8/8/k6K/8 w - - 0 1',
      );
      final controller = PuzzleController(puzzle);
      expect(controller.tryMove(Move.parseUci('a7a8n')), isFalse);
      expect(controller.tryMove(Move.parseUci('a7a8q')), isTrue);
      expect(controller.status, PuzzleStatus.solved);
    });
  });

  group('PlayController with simulated board stream', () {
    PlayController controller() => PlayController(
      api: LichessApi(
        client: MockClient((_) async => http.Response('{}', 200)),
      ),
    );

    test('gameFull then gameState drive phase and turn', () {
      final play = controller();
      play.setLoggedIn('Marco');
      expect(play.phase, PlayPhase.idle);
      play.applyBoardJson({
        'type': 'gameFull',
        'id': 'g1',
        'rated': true,
        'speed': 'rapid',
        'initialFen': 'startpos',
        'white': {
          'user': {'name': 'Marco'},
          'rating': 1800,
        },
        'black': {
          'user': {'name': 'Opp'},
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
      expect(play.phase, PlayPhase.playing);
      expect(play.isMyTurn, isTrue);
      expect(play.clock?.white, const Duration(minutes: 10));

      play.applyBoardJson({
        'type': 'gameState',
        'moves': 'e2e4',
        'wtime': 598000,
        'btime': 600000,
        'status': 'started',
      });
      expect(play.isMyTurn, isFalse);

      play.applyBoardJson({
        'type': 'gameState',
        'moves': 'e2e4 e7e5',
        'wtime': 598000,
        'btime': 599000,
        'status': 'resign',
        'winner': 'white',
      });
      expect(play.phase, PlayPhase.finished);
      expect(play.game?.winner, Side.white);
      expect(play.clock?.running, isFalse);
    });

    test('logout resets state', () {
      final play = controller();
      play.setLoggedIn('Marco');
      play.setLoggedOut();
      expect(play.phase, PlayPhase.loggedOut);
      expect(play.game, isNull);
    });
  });
}
