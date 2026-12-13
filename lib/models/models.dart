import '../chess/chess.dart';

/// Data models parsed from Lichess API JSON. Parsing is defensive: unknown
/// or missing fields degrade to sensible defaults instead of crashing the
/// TV UI.

String _asString(Object? value, [String fallback = '']) =>
    value is String ? value : fallback;

int? _asInt(Object? value) => value is num ? value.toInt() : null;

class TvPlayer {
  const TvPlayer({
    required this.name,
    this.title,
    this.rating,
    this.seconds,
    this.side,
  });

  final String name;
  final String? title;
  final int? rating;
  final int? seconds;
  final Side? side;

  String get displayName =>
      title == null || title!.isEmpty ? name : '$title $name';

  factory TvPlayer.fromJson(Map<String, dynamic> json) {
    final user = json['user'];
    final userMap = user is Map ? user.cast<String, dynamic>() : json;
    final color = _asString(json['color']);
    return TvPlayer(
      name: _asString(userMap['name'], 'Sconosciuto'),
      title: userMap['title'] is String ? userMap['title'] as String : null,
      rating: _asInt(json['rating']),
      seconds: _asInt(json['seconds']),
      side: color == 'white'
          ? Side.white
          : color == 'black'
          ? Side.black
          : null,
    );
  }
}

class TvChannel {
  const TvChannel({
    required this.key,
    required this.gameId,
    required this.player,
    this.color,
    this.rating,
  });

  final String key;
  final String gameId;
  final TvPlayer player;
  final Side? color;
  final int? rating;

  String get label => channelLabel(key);

  static String channelLabel(String key) => switch (key) {
    'best' => 'In evidenza',
    'bullet' => 'Bullet',
    'blitz' => 'Blitz',
    'rapid' => 'Rapid',
    'classical' => 'Classical',
    'chess960' => 'Chess960',
    'crazyhouse' => 'Crazyhouse',
    'antichess' => 'Antichess',
    'atomic' => 'Atomic',
    'horde' => 'Horde',
    'kingOfTheHill' => 'King of the Hill',
    'racingKings' => 'Racing Kings',
    'threeCheck' => 'Three-check',
    'bot' => 'Bot',
    'computer' => 'Computer',
    _ => key,
  };

  /// Parses the `/api/tv/channels` payload:
  /// `{ "blitz": {"user": {...}, "rating": 2900, "gameId": "...", "color": "white"}, ... }`
  static List<TvChannel> listFromJson(Map<String, dynamic> json) {
    final channels = <TvChannel>[];
    for (final entry in json.entries) {
      final value = entry.value;
      if (value is! Map) continue;
      final map = value.cast<String, dynamic>();
      final color = _asString(map['color']);
      channels.add(
        TvChannel(
          key: entry.key,
          gameId: _asString(map['gameId']),
          player: TvPlayer.fromJson(map),
          color: color == 'white'
              ? Side.white
              : color == 'black'
              ? Side.black
              : null,
          rating: _asInt(map['rating']),
        ),
      );
    }
    const order = [
      'best',
      'rapid',
      'classical',
      'blitz',
      'bullet',
      'chess960',
      'crazyhouse',
      'threeCheck',
      'kingOfTheHill',
      'antichess',
      'atomic',
      'horde',
      'racingKings',
      'bot',
      'computer',
    ];
    channels.sort((a, b) {
      final ai = order.indexOf(a.key);
      final bi = order.indexOf(b.key);
      return (ai < 0 ? 99 : ai).compareTo(bi < 0 ? 99 : bi);
    });
    return channels;
  }
}

sealed class TvEvent {
  const TvEvent();

  /// Parses one NDJSON line from `/api/tv/{channel}/feed`.
  /// Lines look like `{"t":"featured","d":{...}}` or `{"t":"fen","d":{...}}`.
  /// Returns null for keep-alive/unknown lines.
  static TvEvent? fromJson(Map<String, dynamic> json) {
    final type = _asString(json['t']);
    final data = json['d'];
    if (data is! Map) return null;
    final map = data.cast<String, dynamic>();
    switch (type) {
      case 'featured':
        final players = <TvPlayer>[];
        final rawPlayers = map['players'];
        if (rawPlayers is List) {
          for (final raw in rawPlayers) {
            if (raw is Map) {
              players.add(TvPlayer.fromJson(raw.cast<String, dynamic>()));
            }
          }
        }
        TvPlayer bySide(Side side) => players.firstWhere(
          (player) => player.side == side,
          orElse: () => const TvPlayer(name: 'Sconosciuto'),
        );
        return TvFeaturedEvent(
          gameId: _asString(map['id']),
          fen: _asString(map['fen'], ChessPosition.initialFen),
          orientation: _asString(map['orientation']) == 'black'
              ? Side.black
              : Side.white,
          white: bySide(Side.white),
          black: bySide(Side.black),
        );
      case 'fen':
        return TvFenEvent(
          fen: _asString(map['fen']),
          lastMove: map['lm'] is String ? map['lm'] as String : null,
          whiteSeconds: _asInt(map['wc']),
          blackSeconds: _asInt(map['bc']),
        );
      default:
        return null;
    }
  }
}

class TvFeaturedEvent extends TvEvent {
  const TvFeaturedEvent({
    required this.gameId,
    required this.fen,
    required this.orientation,
    required this.white,
    required this.black,
  });

  final String gameId;
  final String fen;
  final Side orientation;
  final TvPlayer white;
  final TvPlayer black;
}

class TvFenEvent extends TvEvent {
  const TvFenEvent({
    required this.fen,
    this.lastMove,
    this.whiteSeconds,
    this.blackSeconds,
  });

  final String fen;
  final String? lastMove;
  final int? whiteSeconds;
  final int? blackSeconds;
}

class PuzzleData {
  const PuzzleData({
    required this.id,
    required this.rating,
    required this.themes,
    required this.solution,
    required this.initialFen,
    this.lastMove,
    this.plays,
  });

  final String id;
  final int rating;
  final List<String> themes;

  /// UCI moves; the first one is the move the user has to find.
  final List<String> solution;
  final String initialFen;
  final String? lastMove;
  final int? plays;

  Side get playerSide => ChessPosition.parseFen(initialFen).turn;

  /// Parses `/api/puzzle/daily` and `/api/puzzle/next` payloads.
  /// Modern responses include `puzzle.fen`; older ones require replaying
  /// the source game PGN up to `initialPly` (the ply of the opponent's
  /// last move, so replay initialPly + 1 moves).
  factory PuzzleData.fromJson(Map<String, dynamic> json) {
    final puzzleRaw = json['puzzle'];
    final puzzle = puzzleRaw is Map
        ? puzzleRaw.cast<String, dynamic>()
        : const <String, dynamic>{};
    final gameRaw = json['game'];
    final game = gameRaw is Map
        ? gameRaw.cast<String, dynamic>()
        : const <String, dynamic>{};

    final solution = <String>[];
    final rawSolution = puzzle['solution'];
    if (rawSolution is List) {
      solution.addAll(rawSolution.whereType<String>());
    }
    final themes = <String>[];
    final rawThemes = puzzle['themes'];
    if (rawThemes is List) {
      themes.addAll(rawThemes.whereType<String>());
    }

    var fen = _asString(puzzle['fen']);
    if (fen.isEmpty) {
      final pgn = _asString(game['pgn']);
      final initialPly = _asInt(puzzle['initialPly']) ?? 0;
      fen = replayPgn(pgn, plies: initialPly + 1).toFen();
    }

    return PuzzleData(
      id: _asString(puzzle['id'], 'unknown'),
      rating: _asInt(puzzle['rating']) ?? 1500,
      themes: themes,
      solution: solution,
      initialFen: fen,
      lastMove: puzzle['lastMove'] is String
          ? puzzle['lastMove'] as String
          : null,
      plays: _asInt(puzzle['plays']),
    );
  }
}

class AccountInfo {
  const AccountInfo({required this.id, required this.username, this.title});

  final String id;
  final String username;
  final String? title;

  factory AccountInfo.fromJson(Map<String, dynamic> json) => AccountInfo(
    id: _asString(json['id']),
    username: _asString(json['username'], 'Sconosciuto'),
    title: json['title'] is String ? json['title'] as String : null,
  );
}

/// A game state coming from the Board API stream.
class BoardGame {
  const BoardGame({
    required this.id,
    required this.whiteName,
    required this.blackName,
    this.whiteRating,
    this.blackRating,
    this.initialFen = ChessPosition.initialFen,
    this.moves = const [],
    this.whiteTimeMs,
    this.blackTimeMs,
    this.status = 'started',
    this.winner,
    this.myColor,
    this.rated = false,
    this.speed,
  });

  final String id;
  final String whiteName;
  final String blackName;
  final int? whiteRating;
  final int? blackRating;
  final String initialFen;

  /// UCI moves played so far, space separated in the API.
  final List<String> moves;
  final int? whiteTimeMs;
  final int? blackTimeMs;
  final String status;
  final Side? winner;
  final Side? myColor;
  final bool rated;
  final String? speed;

  bool get isFinished => status != 'started' && status != 'created';

  ChessPosition get position {
    var pos = ChessPosition.parseFen(
      initialFen == 'startpos' ? ChessPosition.initialFen : initialFen,
    );
    for (final uci in moves) {
      pos = pos.applyUci(uci);
    }
    return pos;
  }

  bool get isMyTurn => myColor != null && position.turn == myColor;

  BoardGame copyWith({
    List<String>? moves,
    int? whiteTimeMs,
    int? blackTimeMs,
    String? status,
    Side? winner,
    Side? myColor,
  }) {
    return BoardGame(
      id: id,
      whiteName: whiteName,
      blackName: blackName,
      whiteRating: whiteRating,
      blackRating: blackRating,
      initialFen: initialFen,
      moves: moves ?? this.moves,
      whiteTimeMs: whiteTimeMs ?? this.whiteTimeMs,
      blackTimeMs: blackTimeMs ?? this.blackTimeMs,
      status: status ?? this.status,
      winner: winner ?? this.winner,
      myColor: myColor ?? this.myColor,
      rated: rated,
      speed: speed,
    );
  }

  static Side? _sideFromString(Object? value) => switch (value) {
    'white' => Side.white,
    'black' => Side.black,
    _ => null,
  };

  static List<String> _movesFromString(Object? value) {
    if (value is! String || value.trim().isEmpty) return const [];
    return value.trim().split(RegExp(r'\s+'));
  }

  /// Parses the `gameFull` event of `/api/board/game/stream/{gameId}`.
  factory BoardGame.fromGameFullJson(
    Map<String, dynamic> json, {
    String? myUsername,
  }) {
    Map<String, dynamic> playerMap(String key) {
      final raw = json[key];
      return raw is Map ? raw.cast<String, dynamic>() : const {};
    }

    String playerName(Map<String, dynamic> player) {
      final user = player['user'];
      if (user is Map) return _asString(user['name'], 'Sconosciuto');
      if (player['aiLevel'] != null) {
        return 'Stockfish livello ${player['aiLevel']}';
      }
      return 'Sconosciuto';
    }

    final white = playerMap('white');
    final black = playerMap('black');
    final whiteName = playerName(white);
    final blackName = playerName(black);
    Side? myColor;
    if (myUsername != null) {
      if (whiteName.toLowerCase() == myUsername.toLowerCase()) {
        myColor = Side.white;
      } else if (blackName.toLowerCase() == myUsername.toLowerCase()) {
        myColor = Side.black;
      }
    }
    final stateRaw = json['state'];
    final state = stateRaw is Map
        ? stateRaw.cast<String, dynamic>()
        : const <String, dynamic>{};
    return BoardGame(
      id: _asString(json['id']),
      whiteName: whiteName,
      blackName: blackName,
      whiteRating: _asInt(white['rating']),
      blackRating: _asInt(black['rating']),
      initialFen: _asString(json['initialFen'], ChessPosition.initialFen),
      moves: _movesFromString(state['moves']),
      whiteTimeMs: _asInt(state['wtime']),
      blackTimeMs: _asInt(state['btime']),
      status: _asString(state['status'], 'started'),
      winner: _sideFromString(state['winner']),
      myColor: myColor,
      rated: json['rated'] == true,
      speed: json['speed'] is String ? json['speed'] as String : null,
    );
  }

  /// Applies a `gameState` event, returning the updated game.
  BoardGame applyGameStateJson(Map<String, dynamic> json) {
    return copyWith(
      moves: _movesFromString(json['moves']),
      whiteTimeMs: _asInt(json['wtime']),
      blackTimeMs: _asInt(json['btime']),
      status: _asString(json['status'], status),
      winner: _sideFromString(json['winner']),
    );
  }
}

/// Events from `/api/stream/event`.
sealed class IncomingEvent {
  const IncomingEvent();

  static IncomingEvent? fromJson(Map<String, dynamic> json) {
    final type = _asString(json['type']);
    switch (type) {
      case 'gameStart':
        final game = json['game'];
        if (game is Map) {
          final map = game.cast<String, dynamic>();
          return GameStartEvent(
            gameId: _asString(map['gameId'] ?? map['id']),
            color: BoardGame._sideFromString(map['color']),
          );
        }
        return null;
      case 'gameFinish':
        final game = json['game'];
        if (game is Map) {
          final map = game.cast<String, dynamic>();
          return GameFinishEvent(gameId: _asString(map['gameId'] ?? map['id']));
        }
        return null;
      case 'challenge':
        return const ChallengeEvent();
      case 'challengeCanceled':
      case 'challengeDeclined':
        return const ChallengeCanceledEvent();
      default:
        return null;
    }
  }
}

class GameStartEvent extends IncomingEvent {
  const GameStartEvent({required this.gameId, this.color});
  final String gameId;
  final Side? color;
}

class GameFinishEvent extends IncomingEvent {
  const GameFinishEvent({required this.gameId});
  final String gameId;
}

class ChallengeEvent extends IncomingEvent {
  const ChallengeEvent();
}

class ChallengeCanceledEvent extends IncomingEvent {
  const ChallengeCanceledEvent();
}
