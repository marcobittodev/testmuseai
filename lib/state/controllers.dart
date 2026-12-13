import 'dart:async';

import '../chess/chess.dart';
import '../models/models.dart';
import '../services/lichess_api.dart';

/// Pure-ish state logic for the three features, kept out of the widgets so
/// it can be unit-tested with simulated streams.

String formatClock(Duration duration) {
  if (duration.isNegative) duration = Duration.zero;
  final totalSeconds = duration.inSeconds;
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  final mm = minutes.toString().padLeft(2, '0');
  final ss = seconds.toString().padLeft(2, '0');
  if (hours > 0) return '$hours:$mm:$ss';
  // Tenths under 20 seconds, like Lichess.
  if (totalSeconds < 20 && duration.inMilliseconds > 0) {
    final tenths = (duration.inMilliseconds % 1000) ~/ 100;
    return '$mm:$ss.$tenths';
  }
  return '$mm:$ss';
}

/// A chess clock that counts down locally between server updates.
class ClockState {
  ClockState({
    required this.white,
    required this.black,
    required this.turn,
    required this.updatedAt,
    this.running = true,
  });

  final Duration white;
  final Duration black;
  final Side turn;
  final DateTime updatedAt;
  final bool running;

  Duration whiteAt(DateTime now) =>
      running && turn == Side.white ? _minus(white, now) : white;

  Duration blackAt(DateTime now) =>
      running && turn == Side.black ? _minus(black, now) : black;

  Duration _minus(Duration base, DateTime now) {
    final elapsed = now.difference(updatedAt);
    final result = base - elapsed;
    return result.isNegative ? Duration.zero : result;
  }

  ClockState copyWith({
    Duration? white,
    Duration? black,
    Side? turn,
    DateTime? updatedAt,
    bool? running,
  }) {
    return ClockState(
      white: white ?? this.white,
      black: black ?? this.black,
      turn: turn ?? this.turn,
      updatedAt: updatedAt ?? this.updatedAt,
      running: running ?? this.running,
    );
  }
}

/// Exponential backoff with a cap, used for stream reconnection.
/// A 429 from Lichess means "wait about a minute".
Duration reconnectDelay(int attempt, {bool rateLimited = false}) {
  if (rateLimited) return const Duration(seconds: 60);
  final seconds = 2 << attempt.clamp(0, 5); // 2,4,8,16,32,64
  return Duration(seconds: seconds > 60 ? 60 : seconds);
}

class WatchState {
  const WatchState({
    this.channel,
    this.gameId,
    this.fen = ChessPosition.initialFen,
    this.orientation = Side.white,
    this.white,
    this.black,
    this.lastMove,
    this.clock,
    this.finished = false,
    this.error,
    this.loading = true,
    this.demo = false,
  });

  final String? channel;
  final String? gameId;
  final String fen;
  final Side orientation;
  final TvPlayer? white;
  final TvPlayer? black;
  final String? lastMove;
  final ClockState? clock;
  final bool finished;
  final String? error;
  final bool loading;
  final bool demo;

  ChessPosition get position {
    try {
      // TV fen events may contain only the board part plus side to move.
      return ChessPosition.parseFen(fen);
    } on FormatException {
      return ChessPosition.initial();
    }
  }

  WatchState copyWith({
    String? channel,
    String? gameId,
    String? fen,
    Side? orientation,
    TvPlayer? white,
    TvPlayer? black,
    String? lastMove,
    ClockState? clock,
    bool? finished,
    String? error,
    bool? loading,
    bool? demo,
    bool clearError = false,
    bool clearLastMove = false,
  }) {
    return WatchState(
      channel: channel ?? this.channel,
      gameId: gameId ?? this.gameId,
      fen: fen ?? this.fen,
      orientation: orientation ?? this.orientation,
      white: white ?? this.white,
      black: black ?? this.black,
      lastMove: clearLastMove ? null : (lastMove ?? this.lastMove),
      clock: clock ?? this.clock,
      finished: finished ?? this.finished,
      error: clearError ? null : (error ?? this.error),
      loading: loading ?? this.loading,
      demo: demo ?? this.demo,
    );
  }

  WatchState applyEvent(TvEvent event, {DateTime? now}) {
    final at = now ?? DateTime.now();
    switch (event) {
      case TvFeaturedEvent():
        final isNewGame = event.gameId != gameId;
        return copyWith(
          gameId: event.gameId,
          fen: event.fen,
          orientation: event.orientation,
          white: event.white,
          black: event.black,
          finished: false,
          loading: false,
          clearError: true,
          clock: ClockState(
            white: Duration(seconds: event.white.seconds ?? 0),
            black: Duration(seconds: event.black.seconds ?? 0),
            turn: ChessPosition.parseFen(event.fen).turn,
            updatedAt: at,
          ),
          clearLastMove: isNewGame,
        );
      case TvFenEvent():
        final position = ChessPosition.parseFen(event.fen);
        return copyWith(
          fen: event.fen,
          lastMove: event.lastMove ?? lastMove,
          loading: false,
          clearError: true,
          clock: ClockState(
            white: Duration(
              seconds: event.whiteSeconds ?? clock?.white.inSeconds ?? 0,
            ),
            black: Duration(
              seconds: event.blackSeconds ?? clock?.black.inSeconds ?? 0,
            ),
            turn: position.turn,
            updatedAt: at,
          ),
        );
    }
  }
}

enum PuzzleStatus { playing, wrong, solved, showingSolution }

class PuzzleController {
  PuzzleController(this.puzzle)
    : position = ChessPosition.parseFen(puzzle.initialFen);

  final PuzzleData puzzle;
  ChessPosition position;
  int solutionIndex = 0;
  PuzzleStatus status = PuzzleStatus.playing;
  int mistakes = 0;
  String? lastMoveUci;

  Side get playerSide => ChessPosition.parseFen(puzzle.initialFen).turn;
  bool get isPlayerTurn => position.turn == playerSide;
  String? get expectedMove => solutionIndex < puzzle.solution.length
      ? puzzle.solution[solutionIndex]
      : null;

  /// Attempts the user's move. Returns true when it matches the solution
  /// (or delivers checkmate, which Lichess also accepts).
  bool tryMove(Move move) {
    if (status == PuzzleStatus.solved ||
        status == PuzzleStatus.showingSolution) {
      return false;
    }
    if (!position.isLegal(move)) return false;
    final expected = expectedMove;
    if (expected == null) return false;
    final next = position.makeMove(move);
    if (move.uci != expected && !next.isCheckmate) {
      mistakes++;
      status = PuzzleStatus.wrong;
      return false;
    }
    position = next;
    lastMoveUci = move.uci;
    solutionIndex++;
    status = PuzzleStatus.playing;
    if (solutionIndex >= puzzle.solution.length || next.isCheckmate) {
      status = PuzzleStatus.solved;
    }
    return true;
  }

  /// Plays the opponent's reply from the solution line, if any.
  bool playOpponentReply() {
    if (status != PuzzleStatus.playing || isPlayerTurn) return false;
    final reply = expectedMove;
    if (reply == null) {
      status = PuzzleStatus.solved;
      return false;
    }
    position = position.applyUci(reply);
    lastMoveUci = reply;
    solutionIndex++;
    if (solutionIndex >= puzzle.solution.length) {
      status = PuzzleStatus.solved;
    }
    return true;
  }

  void reset() {
    position = ChessPosition.parseFen(puzzle.initialFen);
    solutionIndex = 0;
    mistakes = 0;
    lastMoveUci = null;
    status = PuzzleStatus.playing;
  }

  /// Reveals the whole solution line on the board.
  void showSolution() {
    var pos = ChessPosition.parseFen(puzzle.initialFen);
    for (final uci in puzzle.solution) {
      pos = pos.applyUci(uci);
      lastMoveUci = uci;
    }
    position = pos;
    solutionIndex = puzzle.solution.length;
    status = PuzzleStatus.showingSolution;
  }
}

enum PlayPhase { loggedOut, idle, seeking, playing, finished, error }

class PlayController {
  PlayController({required this.api});

  final LichessApi api;

  PlayPhase phase = PlayPhase.loggedOut;
  BoardGame? game;
  String? error;
  String? username;
  ClockState? clock;

  StreamSubscription<IncomingEvent>? _eventsSub;
  StreamSubscription<Map<String, dynamic>>? _gameSub;
  StreamSubscription<void>? _seekSub;

  bool get isMyTurn => game?.isMyTurn ?? false;

  void setLoggedIn(String username) {
    this.username = username;
    if (phase == PlayPhase.loggedOut) phase = PlayPhase.idle;
  }

  void setLoggedOut() {
    username = null;
    phase = PlayPhase.loggedOut;
    game = null;
  }

  /// Starts listening for gameStart events. [onChange] is called whenever
  /// the visible state changes (the widget layer calls setState).
  void listenEvents(String token, void Function() onChange) {
    _eventsSub?.cancel();
    _eventsSub = api
        .incomingEvents(token)
        .listen(
          (event) {
            switch (event) {
              case GameStartEvent():
                _seekSub?.cancel();
                phase = PlayPhase.playing;
                error = null;
                _listenGame(token, event.gameId, event.color, onChange);
                onChange();
              case GameFinishEvent():
                if (game?.id == event.gameId) {
                  phase = PlayPhase.finished;
                  onChange();
                }
              case ChallengeEvent():
              case ChallengeCanceledEvent():
                break;
            }
          },
          onError: (Object e) {
            error = e.toString();
            phase = PlayPhase.error;
            onChange();
          },
        );
  }

  void _listenGame(
    String token,
    String gameId,
    Side? myColor,
    void Function() onChange,
  ) {
    _gameSub?.cancel();
    _gameSub = api
        .boardGameStream(token, gameId)
        .listen(
          (json) {
            applyBoardJson(json, myColor: myColor);
            onChange();
          },
          onError: (Object e) {
            error = e.toString();
            onChange();
          },
        );
  }

  /// Applies one Board API stream object. Exposed for tests with
  /// simulated streams.
  void applyBoardJson(Map<String, dynamic> json, {Side? myColor}) {
    final type = json['type'];
    if (type == 'gameFull') {
      game = BoardGame.fromGameFullJson(json, myUsername: username);
      if (myColor != null && game!.myColor == null) {
        game = game!.copyWith(myColor: myColor);
      }
      phase = game!.isFinished ? PlayPhase.finished : PlayPhase.playing;
    } else if (type == 'gameState' && game != null) {
      game = game!.applyGameStateJson(json);
      if (game!.isFinished) phase = PlayPhase.finished;
    } else {
      return;
    }
    final current = game!;
    clock = ClockState(
      white: Duration(milliseconds: current.whiteTimeMs ?? 0),
      black: Duration(milliseconds: current.blackTimeMs ?? 0),
      turn: current.position.turn,
      updatedAt: DateTime.now(),
      running: !current.isFinished,
    );
  }

  Future<void> seek(
    String token, {
    required int timeMinutes,
    required int incrementSeconds,
    required bool rated,
    required void Function() onChange,
  }) async {
    phase = PlayPhase.seeking;
    error = null;
    onChange();
    await _seekSub?.cancel();
    _seekSub = api
        .createSeek(
          token: token,
          timeMinutes: timeMinutes,
          incrementSeconds: incrementSeconds,
          rated: rated,
        )
        .listen(
          (_) {},
          onError: (Object e) {
            error = e.toString();
            phase = PlayPhase.error;
            onChange();
          },
          onDone: () {
            if (phase == PlayPhase.seeking) {
              phase = PlayPhase.idle;
              onChange();
            }
          },
        );
  }

  Future<void> cancelSeek(void Function() onChange) async {
    await _seekSub?.cancel();
    _seekSub = null;
    if (phase == PlayPhase.seeking) phase = PlayPhase.idle;
    onChange();
  }

  Future<void> makeMove(String token, Move move) async {
    final current = game;
    if (current == null || !current.isMyTurn) return;
    if (!current.position.isLegal(move)) return;
    await api.boardMove(token, current.id, move.uci);
  }

  Future<void> resign(String token) async {
    final current = game;
    if (current == null) return;
    // Abort is only possible before the first moves; resign otherwise.
    if (current.moves.length < 2) {
      await api.boardAbort(token, current.id);
    } else {
      await api.boardResign(token, current.id);
    }
  }

  Future<void> offerDraw(String token) async {
    final current = game;
    if (current == null) return;
    await api.boardDraw(token, current.id, accept: true);
  }

  void dispose() {
    _eventsSub?.cancel();
    _gameSub?.cancel();
    _seekSub?.cancel();
  }
}
