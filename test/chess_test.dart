import 'package:flutter_test/flutter_test.dart';
import 'package:knight_tv/chess/chess.dart';

int perft(ChessPosition position, int depth) {
  if (depth == 0) return 1;
  var nodes = 0;
  for (final move in position.legalMoves()) {
    nodes += perft(position.makeMove(move), depth - 1);
  }
  return nodes;
}

void main() {
  group('FEN', () {
    test('initial position round-trips', () {
      final position = ChessPosition.initial();
      expect(position.toFen(), ChessPosition.initialFen);
      expect(position.turn, Side.white);
      expect(position.pieceAt(parseSquare('e1'))?.type, PieceType.king);
      expect(position.pieceAt(parseSquare('e8'))?.side, Side.black);
      expect(position.pieceAt(parseSquare('e4')), isNull);
    });

    test('parses side, castling, en passant and counters', () {
      final position = ChessPosition.parseFen(
        'r3k2r/pppppppp/8/8/4P3/8/PPPP1PPP/R3K2R b KQkq e3 0 5',
      );
      expect(position.turn, Side.black);
      expect(position.castling, {'K', 'Q', 'k', 'q'});
      expect(position.enPassantSquare, parseSquare('e3'));
      expect(position.fullmoveNumber, 5);
      expect(
        position.toFen(),
        'r3k2r/pppppppp/8/8/4P3/8/PPPP1PPP/R3K2R b KQkq e3 0 5',
      );
    });

    test('board-only FEN from TV feed parses', () {
      final position = ChessPosition.parseFen(
        'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b',
      );
      expect(position.turn, Side.black);
    });

    test('invalid FEN throws', () {
      expect(() => ChessPosition.parseFen('8/8'), throwsFormatException);
      expect(
        () => ChessPosition.parseFen('9/8/8/8/8/8/8/8 w - - 0 1'),
        throwsFormatException,
      );
      expect(() => parseSquare('z9'), throwsFormatException);
      expect(() => Move.parseUci('e9e4'), throwsFormatException);
    });
  });

  group('move generation', () {
    test('initial position has 20 legal moves', () {
      expect(ChessPosition.initial().legalMoves(), hasLength(20));
    });

    test('perft depth 2 and 3 match known values', () {
      final position = ChessPosition.initial();
      expect(perft(position, 2), 400);
      expect(perft(position, 3), 8902);
    });

    test('perft on a tactical position (kiwipete) depth 2', () {
      final position = ChessPosition.parseFen(
        'r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1',
      );
      expect(perft(position, 1), 48);
      expect(perft(position, 2), 2039);
    });

    test('e2e4 sets en passant square and switches turn', () {
      final position = ChessPosition.initial().applyUci('e2e4');
      expect(position.turn, Side.black);
      expect(position.enPassantSquare, parseSquare('e3'));
      expect(position.pieceAt(parseSquare('e4'))?.type, PieceType.pawn);
    });

    test('illegal move is rejected', () {
      expect(
        () => ChessPosition.initial().applyUci('e2e5'),
        throwsArgumentError,
      );
      expect(ChessPosition.initial().isLegal(Move.parseUci('e1e2')), isFalse);
    });

    test('pinned piece cannot expose the king', () {
      // White knight on e2 is pinned by the rook on e8 against Ke1.
      final position = ChessPosition.parseFen(
        '4r3/8/8/8/8/8/4N3/4K3 w - - 0 1',
      );
      final knightMoves = position.legalMoves(from: parseSquare('e2'));
      expect(knightMoves, isEmpty);
    });

    test('en passant capture removes the captured pawn', () {
      var position = ChessPosition.initial();
      for (final uci in ['e2e4', 'a7a6', 'e4e5', 'd7d5']) {
        position = position.applyUci(uci);
      }
      expect(position.enPassantSquare, parseSquare('d6'));
      position = position.applyUci('e5d6');
      expect(position.pieceAt(parseSquare('d6'))?.side, Side.white);
      expect(position.pieceAt(parseSquare('d5')), isNull);
    });

    test('promotion generates four moves and promotes', () {
      final position = ChessPosition.parseFen('8/P7/8/8/8/8/k6K/8 w - - 0 1');
      final moves = position.legalMoves(from: parseSquare('a7'));
      expect(moves.where((m) => m.isPromotion), hasLength(4));
      final promoted = position.applyUci('a7a8q');
      expect(promoted.pieceAt(parseSquare('a8'))?.type, PieceType.queen);
      final under = position.applyUci('a7a8n');
      expect(under.pieceAt(parseSquare('a8'))?.type, PieceType.knight);
    });
  });

  group('castling', () {
    test('kingside and queenside castling move the rook', () {
      final position = ChessPosition.parseFen(
        'r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1',
      );
      final kingside = position.applyUci('e1g1');
      expect(kingside.pieceAt(parseSquare('g1'))?.type, PieceType.king);
      expect(kingside.pieceAt(parseSquare('f1'))?.type, PieceType.rook);
      expect(kingside.castling, {'k', 'q'});

      final queenside = position.applyUci('e1c1');
      expect(queenside.pieceAt(parseSquare('c1'))?.type, PieceType.king);
      expect(queenside.pieceAt(parseSquare('d1'))?.type, PieceType.rook);
    });

    test('cannot castle through check', () {
      // Black rook on f8 attacks f1, so O-O is illegal but O-O-O is fine.
      final position = ChessPosition.parseFen(
        '5r2/8/8/8/8/8/8/R3K2R w KQ - 0 1',
      );
      expect(position.isLegal(Move.parseUci('e1g1')), isFalse);
      expect(position.isLegal(Move.parseUci('e1c1')), isTrue);
    });

    test('cannot castle out of check', () {
      final position = ChessPosition.parseFen(
        '4r3/8/8/8/8/8/8/R3K2R w KQ - 0 1',
      );
      expect(position.isCheck, isTrue);
      expect(position.isLegal(Move.parseUci('e1g1')), isFalse);
      expect(position.isLegal(Move.parseUci('e1c1')), isFalse);
    });

    test('capturing a rook removes castling rights', () {
      final position = ChessPosition.parseFen(
        'r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1',
      );
      final after = position.applyUci('a1a8');
      expect(after.castling.contains('q'), isFalse);
      expect(after.castling.contains('Q'), isFalse);
    });
  });

  group('game end', () {
    test("fool's mate is checkmate", () {
      var position = ChessPosition.initial();
      for (final uci in ['f2f3', 'e7e5', 'g2g4', 'd8h4']) {
        position = position.applyUci(uci);
      }
      expect(position.isCheck, isTrue);
      expect(position.isCheckmate, isTrue);
      expect(position.legalMoves(), isEmpty);
    });

    test('stalemate detection', () {
      final position = ChessPosition.parseFen('7k/5Q2/6K1/8/8/8/8/8 b - - 0 1');
      expect(position.isCheck, isFalse);
      expect(position.isStalemate, isTrue);
    });
  });

  group('SAN and PGN', () {
    test('generates SAN with disambiguation and check', () {
      final position = ChessPosition.initial();
      expect(position.sanFor(Move.parseUci('e2e4')), 'e4');
      expect(position.sanFor(Move.parseUci('g1f3')), 'Nf3');

      final knights = ChessPosition.parseFen(
        '4k3/8/8/8/8/5N2/8/1N2K3 w - - 0 1',
      );
      // Both knights can reach d2.
      expect(knights.sanFor(Move.parseUci('b1d2')), 'Nbd2');
      expect(knights.sanFor(Move.parseUci('f3d2')), 'Nfd2');
    });

    test('parses SAN including castling and promotion', () {
      var position = ChessPosition.initial();
      for (final san in ['e4', 'e5', 'Nf3', 'Nc6', 'Bb5', 'a6', 'O-O']) {
        position = position.applySan(san);
      }
      expect(position.pieceAt(parseSquare('g1'))?.type, PieceType.king);

      final promo = ChessPosition.parseFen('8/P7/8/8/8/8/k6K/8 w - - 0 1');
      expect(
        promo.applySan('a8=Q').pieceAt(parseSquare('a8'))?.type,
        PieceType.queen,
      );
    });

    test('PGN tokeniser strips numbers, comments and result', () {
      final tokens = pgnSanTokens('1. e4 {best} e5 2. Nf3 Nc6 3. Bb5 a6 1-0');
      expect(tokens, ['e4', 'e5', 'Nf3', 'Nc6', 'Bb5', 'a6']);
    });

    test('replays a PGN to the right position', () {
      final position = replayPgn('e4 e5 Nf3 Nc6 Bb5 a6');
      expect(position.turn, Side.white);
      expect(position.pieceAt(parseSquare('b5'))?.type, PieceType.bishop);
      final partial = replayPgn('e4 e5 Nf3 Nc6', plies: 2);
      expect(partial.pieceAt(parseSquare('e5'))?.side, Side.black);
      expect(partial.pieceAt(parseSquare('f3')), isNull);
    });
  });
}
