/// Pure-Dart chess rules for Knight TV.
///
/// This intentionally has no Flutter or platform dependencies: the same
/// logic can be unit-tested headlessly and reused if the UI layer is ever
/// ported. It implements standard chess only (no variants), which is what
/// the puzzle and Board API flows in this app use.
library;

enum Side {
  white,
  black;

  Side get opposite => this == Side.white ? Side.black : Side.white;
  String get label => this == Side.white ? 'Bianco' : 'Nero';
}

enum PieceType {
  pawn,
  knight,
  bishop,
  rook,
  queen,
  king;

  String get fenLetter => switch (this) {
    PieceType.pawn => 'p',
    PieceType.knight => 'n',
    PieceType.bishop => 'b',
    PieceType.rook => 'r',
    PieceType.queen => 'q',
    PieceType.king => 'k',
  };

  String get sanLetter => switch (this) {
    PieceType.pawn => '',
    PieceType.knight => 'N',
    PieceType.bishop => 'B',
    PieceType.rook => 'R',
    PieceType.queen => 'Q',
    PieceType.king => 'K',
  };

  static PieceType fromFenLetter(String letter) {
    return switch (letter.toLowerCase()) {
      'p' => PieceType.pawn,
      'n' => PieceType.knight,
      'b' => PieceType.bishop,
      'r' => PieceType.rook,
      'q' => PieceType.queen,
      'k' => PieceType.king,
      _ => throw FormatException('Unknown piece letter: $letter'),
    };
  }
}

class Piece {
  const Piece(this.type, this.side);

  final PieceType type;
  final Side side;

  String get fenChar =>
      side == Side.white ? type.fenLetter.toUpperCase() : type.fenLetter;

  /// Unicode glyph. White and black use the filled glyph set with different
  /// text colours in the UI, which reads better at TV distance than the
  /// outline white pieces.
  String get glyph => switch (type) {
    PieceType.king => '♚',
    PieceType.queen => '♛',
    PieceType.rook => '♜',
    PieceType.bishop => '♝',
    PieceType.knight => '♞',
    PieceType.pawn => '♟',
  };

  @override
  bool operator ==(Object other) =>
      other is Piece && other.type == type && other.side == side;

  @override
  int get hashCode => Object.hash(type, side);

  @override
  String toString() => fenChar;
}

/// Squares are indexed 0..63 with 0 = a1, 7 = h1, 56 = a8, 63 = h8.
int squareIndex(int file, int rank) => rank * 8 + file;
int squareFile(int square) => square % 8;
int squareRank(int square) => square ~/ 8;
bool onBoard(int file, int rank) =>
    file >= 0 && file < 8 && rank >= 0 && rank < 8;

String squareName(int square) =>
    '${'abcdefgh'[squareFile(square)]}${squareRank(square) + 1}';

int parseSquare(String name) {
  if (name.length != 2) {
    throw FormatException('Invalid square: $name');
  }
  final file = 'abcdefgh'.indexOf(name[0].toLowerCase());
  final rank = int.tryParse(name[1]);
  if (file < 0 || rank == null || rank < 1 || rank > 8) {
    throw FormatException('Invalid square: $name');
  }
  return squareIndex(file, rank - 1);
}

class Move {
  const Move(this.from, this.to, {this.promotion});

  final int from;
  final int to;
  final PieceType? promotion;

  String get uci =>
      '${squareName(from)}${squareName(to)}${promotion?.fenLetter ?? ''}';

  bool get isPromotion => promotion != null;

  static Move parseUci(String uci) {
    final clean = uci.trim().toLowerCase();
    if (clean.length < 4 || clean.length > 5) {
      throw FormatException('Invalid UCI move: $uci');
    }
    return Move(
      parseSquare(clean.substring(0, 2)),
      parseSquare(clean.substring(2, 4)),
      promotion: clean.length == 5 ? PieceType.fromFenLetter(clean[4]) : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is Move &&
      other.from == from &&
      other.to == to &&
      other.promotion == promotion;

  @override
  int get hashCode => Object.hash(from, to, promotion);

  @override
  String toString() => uci;
}

class ChessPosition {
  ChessPosition({
    required List<Piece?> board,
    required this.turn,
    Set<String>? castling,
    this.enPassantSquare,
    this.halfmoveClock = 0,
    this.fullmoveNumber = 1,
  }) : board = List<Piece?>.unmodifiable(board),
       castling = Set<String>.unmodifiable(castling ?? const <String>{}) {
    if (this.board.length != 64) {
      throw ArgumentError('Board must have 64 squares');
    }
  }

  static const String initialFen =
      'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';

  final List<Piece?> board;
  final Side turn;
  final Set<String> castling;
  final int? enPassantSquare;
  final int halfmoveClock;
  final int fullmoveNumber;

  Piece? pieceAt(int square) => board[square];

  factory ChessPosition.initial() => ChessPosition.parseFen(initialFen);

  factory ChessPosition.parseFen(String fen) {
    final parts = fen.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty) {
      throw const FormatException('Empty FEN');
    }
    final rows = parts[0].split('/');
    if (rows.length != 8) {
      throw FormatException('FEN board must have 8 ranks: $fen');
    }
    final board = List<Piece?>.filled(64, null);
    for (var row = 0; row < 8; row++) {
      final rank = 7 - row;
      var file = 0;
      for (final char in rows[row].split('')) {
        final empty = int.tryParse(char);
        if (empty != null) {
          if (empty < 1 || empty > 8) {
            throw FormatException('Invalid empty count in FEN: $fen');
          }
          file += empty;
        } else {
          if (file > 7) {
            throw FormatException('Too many squares in FEN rank: $fen');
          }
          final side = char == char.toUpperCase() ? Side.white : Side.black;
          board[squareIndex(file, rank)] = Piece(
            PieceType.fromFenLetter(char),
            side,
          );
          file++;
        }
      }
      if (file != 8) {
        throw FormatException('FEN rank does not sum to 8: $fen');
      }
    }
    final turn = parts.length > 1 && parts[1] == 'b' ? Side.black : Side.white;
    final castling = <String>{};
    if (parts.length > 2 && parts[2] != '-') {
      for (final char in parts[2].split('')) {
        if ('KQkq'.contains(char)) castling.add(char);
      }
    }
    int? enPassant;
    if (parts.length > 3 && parts[3] != '-') {
      enPassant = parseSquare(parts[3]);
    }
    return ChessPosition(
      board: board,
      turn: turn,
      castling: castling,
      enPassantSquare: enPassant,
      halfmoveClock: parts.length > 4 ? int.tryParse(parts[4]) ?? 0 : 0,
      fullmoveNumber: parts.length > 5 ? int.tryParse(parts[5]) ?? 1 : 1,
    );
  }

  String toFen() {
    final rows = <String>[];
    for (var rank = 7; rank >= 0; rank--) {
      final buffer = StringBuffer();
      var empty = 0;
      for (var file = 0; file < 8; file++) {
        final piece = board[squareIndex(file, rank)];
        if (piece == null) {
          empty++;
        } else {
          if (empty > 0) {
            buffer.write(empty);
            empty = 0;
          }
          buffer.write(piece.fenChar);
        }
      }
      if (empty > 0) buffer.write(empty);
      rows.add(buffer.toString());
    }
    final castlingFen = castling.isEmpty
        ? '-'
        : ['K', 'Q', 'k', 'q'].where(castling.contains).join();
    final ep = enPassantSquare == null ? '-' : squareName(enPassantSquare!);
    return '${rows.join('/')} ${turn == Side.white ? 'w' : 'b'} '
        '$castlingFen $ep $halfmoveClock $fullmoveNumber';
  }

  int? kingSquare(Side side) {
    for (var square = 0; square < 64; square++) {
      final piece = board[square];
      if (piece != null && piece.type == PieceType.king && piece.side == side) {
        return square;
      }
    }
    return null;
  }

  bool isSquareAttacked(int square, Side bySide) {
    final file = squareFile(square);
    final rank = squareRank(square);

    // Pawns.
    final pawnRank = bySide == Side.white ? rank - 1 : rank + 1;
    for (final df in const [-1, 1]) {
      final f = file + df;
      if (onBoard(f, pawnRank)) {
        final piece = board[squareIndex(f, pawnRank)];
        if (piece != null &&
            piece.side == bySide &&
            piece.type == PieceType.pawn) {
          return true;
        }
      }
    }
    // Knights.
    for (final (df, dr) in const [
      (1, 2),
      (2, 1),
      (-1, 2),
      (-2, 1),
      (1, -2),
      (2, -1),
      (-1, -2),
      (-2, -1),
    ]) {
      final f = file + df;
      final r = rank + dr;
      if (onBoard(f, r)) {
        final piece = board[squareIndex(f, r)];
        if (piece != null &&
            piece.side == bySide &&
            piece.type == PieceType.knight) {
          return true;
        }
      }
    }
    // King.
    for (var df = -1; df <= 1; df++) {
      for (var dr = -1; dr <= 1; dr++) {
        if (df == 0 && dr == 0) continue;
        final f = file + df;
        final r = rank + dr;
        if (onBoard(f, r)) {
          final piece = board[squareIndex(f, r)];
          if (piece != null &&
              piece.side == bySide &&
              piece.type == PieceType.king) {
            return true;
          }
        }
      }
    }
    // Sliding pieces.
    bool ray(List<(int, int)> directions, Set<PieceType> types) {
      for (final (df, dr) in directions) {
        var f = file + df;
        var r = rank + dr;
        while (onBoard(f, r)) {
          final piece = board[squareIndex(f, r)];
          if (piece != null) {
            if (piece.side == bySide && types.contains(piece.type)) {
              return true;
            }
            break;
          }
          f += df;
          r += dr;
        }
      }
      return false;
    }

    if (ray(
      const [(1, 1), (1, -1), (-1, 1), (-1, -1)],
      const {PieceType.bishop, PieceType.queen},
    )) {
      return true;
    }
    if (ray(
      const [(1, 0), (-1, 0), (0, 1), (0, -1)],
      const {PieceType.rook, PieceType.queen},
    )) {
      return true;
    }
    return false;
  }

  bool get isCheck {
    final king = kingSquare(turn);
    return king != null && isSquareAttacked(king, turn.opposite);
  }

  List<Move> _pseudoMovesFor(int from) {
    final piece = board[from];
    if (piece == null || piece.side != turn) return const [];
    final file = squareFile(from);
    final rank = squareRank(from);
    final moves = <Move>[];

    void addStep(int f, int r) {
      if (!onBoard(f, r)) return;
      final target = board[squareIndex(f, r)];
      if (target == null || target.side != turn) {
        moves.add(Move(from, squareIndex(f, r)));
      }
    }

    void addSlides(List<(int, int)> directions) {
      for (final (df, dr) in directions) {
        var f = file + df;
        var r = rank + dr;
        while (onBoard(f, r)) {
          final target = board[squareIndex(f, r)];
          if (target == null) {
            moves.add(Move(from, squareIndex(f, r)));
          } else {
            if (target.side != turn) {
              moves.add(Move(from, squareIndex(f, r)));
            }
            break;
          }
          f += df;
          r += dr;
        }
      }
    }

    switch (piece.type) {
      case PieceType.pawn:
        final direction = turn == Side.white ? 1 : -1;
        final startRank = turn == Side.white ? 1 : 6;
        final promotionRank = turn == Side.white ? 7 : 0;

        void addPawnMove(int to) {
          if (squareRank(to) == promotionRank) {
            for (final promotion in const [
              PieceType.queen,
              PieceType.rook,
              PieceType.bishop,
              PieceType.knight,
            ]) {
              moves.add(Move(from, to, promotion: promotion));
            }
          } else {
            moves.add(Move(from, to));
          }
        }

        final oneRank = rank + direction;
        if (onBoard(file, oneRank) &&
            board[squareIndex(file, oneRank)] == null) {
          addPawnMove(squareIndex(file, oneRank));
          final twoRank = rank + 2 * direction;
          if (rank == startRank && board[squareIndex(file, twoRank)] == null) {
            moves.add(Move(from, squareIndex(file, twoRank)));
          }
        }
        for (final df in const [-1, 1]) {
          final f = file + df;
          if (!onBoard(f, oneRank)) continue;
          final to = squareIndex(f, oneRank);
          final target = board[to];
          if ((target != null && target.side != turn) ||
              to == enPassantSquare) {
            addPawnMove(to);
          }
        }
      case PieceType.knight:
        for (final (df, dr) in const [
          (1, 2),
          (2, 1),
          (-1, 2),
          (-2, 1),
          (1, -2),
          (2, -1),
          (-1, -2),
          (-2, -1),
        ]) {
          addStep(file + df, rank + dr);
        }
      case PieceType.bishop:
        addSlides(const [(1, 1), (1, -1), (-1, 1), (-1, -1)]);
      case PieceType.rook:
        addSlides(const [(1, 0), (-1, 0), (0, 1), (0, -1)]);
      case PieceType.queen:
        addSlides(const [
          (1, 1),
          (1, -1),
          (-1, 1),
          (-1, -1),
          (1, 0),
          (-1, 0),
          (0, 1),
          (0, -1),
        ]);
      case PieceType.king:
        for (var df = -1; df <= 1; df++) {
          for (var dr = -1; dr <= 1; dr++) {
            if (df == 0 && dr == 0) continue;
            addStep(file + df, rank + dr);
          }
        }
        moves.addAll(_castlingMoves(from));
    }
    return moves;
  }

  List<Move> _castlingMoves(int kingFrom) {
    final moves = <Move>[];
    final homeRank = turn == Side.white ? 0 : 7;
    if (kingFrom != squareIndex(4, homeRank) || isCheck) return moves;
    final enemy = turn.opposite;

    bool emptyAndSafe(List<int> files, List<int> safeFiles) {
      for (final f in files) {
        if (board[squareIndex(f, homeRank)] != null) return false;
      }
      for (final f in safeFiles) {
        if (isSquareAttacked(squareIndex(f, homeRank), enemy)) return false;
      }
      return true;
    }

    final kingSideRight = turn == Side.white ? 'K' : 'k';
    final queenSideRight = turn == Side.white ? 'Q' : 'q';
    if (castling.contains(kingSideRight) &&
        board[squareIndex(7, homeRank)]?.type == PieceType.rook &&
        board[squareIndex(7, homeRank)]?.side == turn &&
        emptyAndSafe(const [5, 6], const [5, 6])) {
      moves.add(Move(kingFrom, squareIndex(6, homeRank)));
    }
    if (castling.contains(queenSideRight) &&
        board[squareIndex(0, homeRank)]?.type == PieceType.rook &&
        board[squareIndex(0, homeRank)]?.side == turn &&
        emptyAndSafe(const [1, 2, 3], const [2, 3])) {
      moves.add(Move(kingFrom, squareIndex(2, homeRank)));
    }
    return moves;
  }

  /// Applies a move without checking legality beyond basic sanity. Callers
  /// that accept user input should check [isLegal] first.
  ChessPosition makeMove(Move move) {
    final piece = board[move.from];
    if (piece == null) {
      throw ArgumentError('No piece on ${squareName(move.from)}');
    }
    final next = List<Piece?>.of(board);
    final captured = next[move.to];
    next[move.from] = null;

    // En passant capture removes the pawn beside the destination.
    final isEnPassant =
        piece.type == PieceType.pawn &&
        move.to == enPassantSquare &&
        captured == null &&
        squareFile(move.from) != squareFile(move.to);
    if (isEnPassant) {
      next[squareIndex(squareFile(move.to), squareRank(move.from))] = null;
    }

    next[move.to] = move.promotion == null
        ? piece
        : Piece(move.promotion!, piece.side);

    // Castling also moves the rook.
    if (piece.type == PieceType.king &&
        (squareFile(move.to) - squareFile(move.from)).abs() == 2) {
      final rank = squareRank(move.from);
      if (squareFile(move.to) == 6) {
        next[squareIndex(5, rank)] = next[squareIndex(7, rank)];
        next[squareIndex(7, rank)] = null;
      } else if (squareFile(move.to) == 2) {
        next[squareIndex(3, rank)] = next[squareIndex(0, rank)];
        next[squareIndex(0, rank)] = null;
      }
    }

    final nextCastling = Set<String>.of(castling);
    if (piece.type == PieceType.king) {
      if (piece.side == Side.white) {
        nextCastling.removeAll(const ['K', 'Q']);
      } else {
        nextCastling.removeAll(const ['k', 'q']);
      }
    }
    void removeRookRight(int square, String right) {
      if (move.from == square || move.to == square) {
        nextCastling.remove(right);
      }
    }

    removeRookRight(squareIndex(7, 0), 'K');
    removeRookRight(squareIndex(0, 0), 'Q');
    removeRookRight(squareIndex(7, 7), 'k');
    removeRookRight(squareIndex(0, 7), 'q');

    int? nextEnPassant;
    if (piece.type == PieceType.pawn &&
        (squareRank(move.to) - squareRank(move.from)).abs() == 2) {
      nextEnPassant = squareIndex(
        squareFile(move.from),
        (squareRank(move.from) + squareRank(move.to)) ~/ 2,
      );
    }

    final isCapture = captured != null || isEnPassant;
    return ChessPosition(
      board: next,
      turn: turn.opposite,
      castling: nextCastling,
      enPassantSquare: nextEnPassant,
      halfmoveClock: (piece.type == PieceType.pawn || isCapture)
          ? 0
          : halfmoveClock + 1,
      fullmoveNumber: turn == Side.black ? fullmoveNumber + 1 : fullmoveNumber,
    );
  }

  bool _leavesKingSafe(Move move) {
    final next = makeMove(move);
    final king = next.kingSquare(turn);
    return king != null && !next.isSquareAttacked(king, turn.opposite);
  }

  List<Move> legalMoves({int? from}) {
    final squares = from != null ? [from] : List<int>.generate(64, (i) => i);
    final result = <Move>[];
    for (final square in squares) {
      final piece = board[square];
      if (piece == null || piece.side != turn) continue;
      for (final move in _pseudoMovesFor(square)) {
        if (_leavesKingSafe(move)) result.add(move);
      }
    }
    return result;
  }

  bool isLegal(Move move) => legalMoves(from: move.from).contains(move);

  bool get isCheckmate => isCheck && legalMoves().isEmpty;
  bool get isStalemate => !isCheck && legalMoves().isEmpty;
  bool get isDrawByFiftyMoves => halfmoveClock >= 100;

  ChessPosition applyUci(String uci) {
    final move = Move.parseUci(uci);
    if (!isLegal(move)) {
      throw ArgumentError('Illegal move $uci in position ${toFen()}');
    }
    return makeMove(move);
  }

  /// SAN for [move] in this position (without check/mate suffix handling
  /// beyond +/#). Used to parse PGN by matching against legal moves.
  String sanFor(Move move) {
    final piece = board[move.from];
    if (piece == null) {
      throw ArgumentError('No piece on ${squareName(move.from)}');
    }
    String san;
    if (piece.type == PieceType.king &&
        (squareFile(move.to) - squareFile(move.from)).abs() == 2) {
      san = squareFile(move.to) == 6 ? 'O-O' : 'O-O-O';
    } else if (piece.type == PieceType.pawn) {
      final isCapture = board[move.to] != null || move.to == enPassantSquare;
      san = isCapture
          ? '${'abcdefgh'[squareFile(move.from)]}x${squareName(move.to)}'
          : squareName(move.to);
      if (move.promotion != null) {
        san += '=${move.promotion!.sanLetter}';
      }
    } else {
      final others = legalMoves()
          .where(
            (candidate) =>
                candidate.to == move.to &&
                candidate.from != move.from &&
                board[candidate.from]?.type == piece.type,
          )
          .toList();
      var disambiguation = '';
      if (others.isNotEmpty) {
        final sameFile = others.any(
          (candidate) => squareFile(candidate.from) == squareFile(move.from),
        );
        final sameRank = others.any(
          (candidate) => squareRank(candidate.from) == squareRank(move.from),
        );
        if (!sameFile) {
          disambiguation = 'abcdefgh'[squareFile(move.from)];
        } else if (!sameRank) {
          disambiguation = '${squareRank(move.from) + 1}';
        } else {
          disambiguation = squareName(move.from);
        }
      }
      final capture = board[move.to] != null ? 'x' : '';
      san =
          '${piece.type.sanLetter}$disambiguation$capture'
          '${squareName(move.to)}';
    }
    final next = makeMove(move);
    if (next.isCheckmate) {
      san += '#';
    } else if (next.isCheck) {
      san += '+';
    }
    return san;
  }

  static String _normalizeSan(String san) =>
      san.replaceAll(RegExp(r'[+#?!]+$'), '').replaceAll('0', 'O');

  Move? moveFromSan(String san) {
    final wanted = _normalizeSan(san.trim());
    for (final move in legalMoves()) {
      if (_normalizeSan(sanFor(move)) == wanted) return move;
    }
    return null;
  }

  ChessPosition applySan(String san) {
    final move = moveFromSan(san);
    if (move == null) {
      throw ArgumentError('Illegal or unknown SAN $san in ${toFen()}');
    }
    return makeMove(move);
  }

  @override
  bool operator ==(Object other) =>
      other is ChessPosition && other.toFen() == toFen();

  @override
  int get hashCode => toFen().hashCode;

  @override
  String toString() => toFen();
}

/// Splits a PGN movetext into SAN tokens, ignoring comments, variations
/// (simple nesting), move numbers, NAGs and the result marker.
List<String> pgnSanTokens(String pgn) {
  var text = pgn.replaceAll(RegExp(r'\{[^}]*\}'), ' ');
  text = text.replaceAll(RegExp(r';[^\n]*'), ' ');
  // Remove variations with nesting.
  final buffer = StringBuffer();
  var depth = 0;
  for (final char in text.split('')) {
    if (char == '(') {
      depth++;
    } else if (char == ')') {
      if (depth > 0) depth--;
    } else if (depth == 0) {
      buffer.write(char);
    }
  }
  text = buffer.toString();
  final tokens = <String>[];
  for (final raw in text.split(RegExp(r'\s+'))) {
    var token = raw.trim();
    if (token.isEmpty) continue;
    token = token.replaceFirst(RegExp(r'^\d+\.(\.\.)?'), '');
    if (token.isEmpty) continue;
    if (const {'1-0', '0-1', '1/2-1/2', '*'}.contains(token)) continue;
    if (token.startsWith(r'$')) continue;
    // A token like "12.e4" was handled above; "12...e5" too.
    token = token.replaceFirst(RegExp(r'^\d+\.\.\.'), '');
    if (token.isNotEmpty) tokens.add(token);
  }
  return tokens;
}

/// Replays the first [plies] SAN moves of [pgn] from the initial position
/// (or all of them when [plies] is null).
ChessPosition replayPgn(String pgn, {int? plies, ChessPosition? from}) {
  var position = from ?? ChessPosition.initial();
  final tokens = pgnSanTokens(pgn);
  final count = plies == null ? tokens.length : plies.clamp(0, tokens.length);
  for (var i = 0; i < count; i++) {
    position = position.applySan(tokens[i]);
  }
  return position;
}
