import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:knight_tv/chess/chess.dart';
import 'package:knight_tv/models/models.dart';
import 'package:knight_tv/services/lichess_api.dart';

void main() {
  group('TvChannel parsing', () {
    test('parses and orders channels', () {
      final channels = TvChannel.listFromJson({
        'blitz': {
          'user': {'name': 'Blitzer', 'title': 'GM'},
          'rating': 2900,
          'gameId': 'abcd1234',
          'color': 'white',
        },
        'rapid': {
          'user': {'name': 'Rapider'},
          'rating': 2500,
          'gameId': 'efgh5678',
          'color': 'black',
        },
        'broken': 'not a map',
      });
      expect(channels.map((c) => c.key), ['rapid', 'blitz']);
      expect(channels.first.player.name, 'Rapider');
      expect(channels.last.player.displayName, 'GM Blitzer');
      expect(channels.last.rating, 2900);
      expect(channels.first.color, Side.black);
    });
  });

  group('TvEvent parsing', () {
    test('featured event', () {
      final event = TvEvent.fromJson({
        't': 'featured',
        'd': {
          'id': 'game1234',
          'orientation': 'black',
          'fen': ChessPosition.initialFen,
          'players': [
            {
              'color': 'white',
              'user': {'name': 'Whitey'},
              'rating': 2700,
              'seconds': 180,
            },
            {
              'color': 'black',
              'user': {'name': 'Blacky', 'title': 'IM'},
              'rating': 2650,
              'seconds': 175,
            },
          ],
        },
      });
      expect(event, isA<TvFeaturedEvent>());
      final featured = event! as TvFeaturedEvent;
      expect(featured.orientation, Side.black);
      expect(featured.white.name, 'Whitey');
      expect(featured.black.displayName, 'IM Blacky');
      expect(featured.black.seconds, 175);
    });

    test('fen event and unknown lines', () {
      final event = TvEvent.fromJson({
        't': 'fen',
        'd': {'fen': '8/8/8/8/8/8/8/K6k w', 'lm': 'e2e4', 'wc': 42, 'bc': 40},
      });
      expect(event, isA<TvFenEvent>());
      final fen = event! as TvFenEvent;
      expect(fen.lastMove, 'e2e4');
      expect(fen.whiteSeconds, 42);
      expect(TvEvent.fromJson({'t': 'somethingElse', 'd': {}}), isNull);
      expect(TvEvent.fromJson({'t': 'fen'}), isNull);
    });
  });

  group('PuzzleData parsing', () {
    test('modern payload with fen', () {
      final puzzle = PuzzleData.fromJson({
        'game': {'id': 'g1', 'pgn': 'e4 e5'},
        'puzzle': {
          'id': 'pnNfB',
          'fen': '6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1',
          'rating': 2083,
          'plays': 43741,
          'themes': ['mateIn1'],
          'lastMove': 'h7h5',
          'solution': ['d1d8'],
          'initialPly': 35,
        },
      });
      expect(puzzle.id, 'pnNfB');
      expect(puzzle.rating, 2083);
      expect(puzzle.solution, ['d1d8']);
      expect(puzzle.playerSide, Side.white);
    });

    test('legacy payload replays PGN up to initialPly + 1', () {
      final puzzle = PuzzleData.fromJson({
        'game': {'id': 'g1', 'pgn': 'e4 e5 Nf3 Nc6'},
        'puzzle': {
          'id': 'old1',
          'rating': 1500,
          'themes': <String>[],
          'solution': ['f1b5'],
          'initialPly': 3,
        },
      });
      final position = ChessPosition.parseFen(puzzle.initialFen);
      expect(position.turn, Side.white);
      expect(position.pieceAt(parseSquare('c6'))?.type, PieceType.knight);
    });
  });

  group('BoardGame parsing', () {
    test('gameFull and gameState', () {
      var game = BoardGame.fromGameFullJson({
        'id': 'game1234',
        'rated': true,
        'speed': 'rapid',
        'initialFen': 'startpos',
        'white': {
          'user': {'name': 'Marco'},
          'rating': 1800,
        },
        'black': {
          'user': {'name': 'Opponent'},
          'rating': 1750,
        },
        'state': {
          'type': 'gameState',
          'moves': '',
          'wtime': 600000,
          'btime': 600000,
          'status': 'started',
        },
      }, myUsername: 'marco');
      expect(game.myColor, Side.white);
      expect(game.isMyTurn, isTrue);
      expect(game.rated, isTrue);

      game = game.applyGameStateJson({
        'type': 'gameState',
        'moves': 'e2e4 e7e5',
        'wtime': 590000,
        'btime': 595000,
        'status': 'started',
      });
      expect(game.moves, ['e2e4', 'e7e5']);
      expect(game.position.turn, Side.white);
      expect(game.whiteTimeMs, 590000);

      game = game.applyGameStateJson({
        'type': 'gameState',
        'moves': 'e2e4 e7e5',
        'wtime': 590000,
        'btime': 0,
        'status': 'mate',
        'winner': 'white',
      });
      expect(game.isFinished, isTrue);
      expect(game.winner, Side.white);
    });

    test('incoming events', () {
      final start = IncomingEvent.fromJson({
        'type': 'gameStart',
        'game': {'gameId': 'abc', 'color': 'black'},
      });
      expect(start, isA<GameStartEvent>());
      expect((start! as GameStartEvent).color, Side.black);
      expect(IncomingEvent.fromJson({'type': 'unknown'}), isNull);
    });
  });

  group('LichessApi with mock HTTP', () {
    LichessApi apiWith(MockClientHandler handler) =>
        LichessApi(client: MockClient(handler));

    test('tvChannels sends User-Agent and parses', () async {
      String? seenUserAgent;
      final api = apiWith((request) async {
        seenUserAgent = request.headers['User-Agent'];
        expect(request.url.path, '/api/tv/channels');
        return http.Response(
          jsonEncode({
            'rapid': {
              'user': {'name': 'Rapider'},
              'rating': 2500,
              'gameId': 'g1',
              'color': 'white',
            },
          }),
          200,
        );
      });
      final channels = await api.tvChannels();
      expect(channels.single.key, 'rapid');
      expect(seenUserAgent, contains('KnightTV'));
    });

    test('daily and next puzzle endpoints', () async {
      final paths = <String>[];
      final api = apiWith((request) async {
        paths.add(request.url.path);
        return http.Response(
          jsonEncode({
            'game': {'pgn': 'e4 e5'},
            'puzzle': {
              'id': 'p1',
              'fen': ChessPosition.initialFen,
              'rating': 1500,
              'solution': ['e2e4'],
              'themes': <String>[],
              'initialPly': 1,
            },
          }),
          200,
        );
      });
      await api.dailyPuzzle();
      await api.nextPuzzle();
      expect(paths, ['/api/puzzle/daily', '/api/puzzle/next']);
    });

    test('429 becomes a rate-limit exception', () async {
      final api = apiWith((_) async => http.Response('slow down', 429));
      await expectLater(
        api.tvChannels(),
        throwsA(
          isA<LichessApiException>().having(
            (e) => e.isRateLimited,
            'isRateLimited',
            isTrue,
          ),
        ),
      );
    });

    test('500 surfaces the server error message', () async {
      final api = apiWith(
        (_) async => http.Response(jsonEncode({'error': 'Boom'}), 500),
      );
      await expectLater(
        api.dailyPuzzle(),
        throwsA(
          isA<LichessApiException>()
              .having((e) => e.statusCode, 'statusCode', 500)
              .having((e) => e.message, 'message', 'Boom'),
        ),
      );
    });

    test('network failure becomes an API exception', () async {
      final api = apiWith((_) async => throw http.ClientException('offline'));
      await expectLater(api.tvChannels(), throwsA(isA<LichessApiException>()));
    });

    test('tv feed streams NDJSON and skips keep-alives', () async {
      final api = LichessApi(
        client: MockClient.streaming((request, bodyStream) async {
          expect(request.url.path, '/api/tv/rapid/feed');
          final lines = [
            jsonEncode({
              't': 'featured',
              'd': {
                'id': 'g1',
                'orientation': 'white',
                'fen': ChessPosition.initialFen,
                'players': [
                  {
                    'color': 'white',
                    'user': {'name': 'W'},
                    'rating': 2700,
                    'seconds': 600,
                  },
                  {
                    'color': 'black',
                    'user': {'name': 'B'},
                    'rating': 2600,
                    'seconds': 600,
                  },
                ],
              },
            }),
            '',
            jsonEncode({
              't': 'fen',
              'd': {
                'fen': 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1',
                'lm': 'e2e4',
                'wc': 599,
                'bc': 600,
              },
            }),
          ];
          return http.StreamedResponse(
            Stream.value(utf8.encode(lines.join('\n'))),
            200,
          );
        }),
      );
      final events = await api.tvFeed('rapid').toList();
      expect(events, hasLength(2));
      expect(events.first, isA<TvFeaturedEvent>());
      expect((events.last as TvFenEvent).lastMove, 'e2e4');
    });

    test('board move posts to the right URL with auth header', () async {
      late http.Request seen;
      final api = apiWith((request) async {
        seen = request;
        return http.Response(jsonEncode({'ok': true}), 200);
      });
      await api.boardMove('secret-token', 'game1234', 'e2e4');
      expect(seen.method, 'POST');
      expect(seen.url.path, '/api/board/game/game1234/move/e2e4');
      expect(seen.headers['Authorization'], 'Bearer secret-token');
    });

    test('seek sends rapid parameters', () async {
      late http.Request seen;
      final api = LichessApi(
        client: MockClient.streaming((request, bodyStream) async {
          seen = request as http.Request;
          return http.StreamedResponse(const Stream.empty(), 200);
        }),
      );
      await api
          .createSeek(
            token: 'tok',
            timeMinutes: 10,
            incrementSeconds: 0,
            rated: true,
          )
          .drain<void>();
      expect(seen.url.path, '/api/board/seek');
      expect(seen.bodyFields['time'], '10');
      expect(seen.bodyFields['increment'], '0');
      expect(seen.bodyFields['rated'], 'true');
      expect(seen.bodyFields['variant'], 'standard');
    });
  });
}
