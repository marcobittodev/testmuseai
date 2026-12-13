import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/models.dart';

class LichessApiException implements Exception {
  LichessApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  bool get isRateLimited => statusCode == 429;
  bool get isUnauthorized => statusCode == 401 || statusCode == 403;

  @override
  String toString() => 'LichessApiException(${statusCode ?? '-'}): $message';
}

/// Client for the public Lichess API (https://lichess.org/api).
///
/// Every request carries an identifying User-Agent as required by Lichess.
/// The HTTP client is injectable so tests can run against a mock transport
/// with no network.
class LichessApi {
  LichessApi({
    http.Client? client,
    this.baseUrl = 'https://lichess.org',
    this.userAgent =
        'KnightTV/1.0 (unofficial Lichess TV client; '
        'https://github.com/knight-tv/knight_tv)',
    this.timeout = const Duration(seconds: 20),
  }) : _client = client ?? http.Client();

  final http.Client _client;
  final String baseUrl;
  final String userAgent;
  final Duration timeout;

  Map<String, String> _headers({String? token, bool ndjson = false}) => {
    'User-Agent': userAgent,
    'Accept': ndjson ? 'application/x-ndjson' : 'application/json',
    if (token != null) 'Authorization': 'Bearer $token',
  };

  Uri _uri(String path, [Map<String, String>? query]) =>
      Uri.parse('$baseUrl$path').replace(queryParameters: query);

  Future<Map<String, dynamic>> _getJson(
    String path, {
    String? token,
    Map<String, String>? query,
  }) async {
    final response = await _send(
      () => _client.get(_uri(path, query), headers: _headers(token: token)),
    );
    return _decodeJsonObject(response);
  }

  Future<http.Response> _send(Future<http.Response> Function() request) async {
    try {
      final response = await request().timeout(timeout);
      if (response.statusCode == 429) {
        throw LichessApiException(
          'Troppe richieste a Lichess, riprova tra un minuto.',
          statusCode: 429,
        );
      }
      if (response.statusCode >= 400) {
        throw LichessApiException(
          _errorMessage(response),
          statusCode: response.statusCode,
        );
      }
      return response;
    } on TimeoutException {
      throw LichessApiException('Timeout di rete, riprova.');
    } on http.ClientException catch (error) {
      throw LichessApiException('Errore di rete: ${error.message}');
    }
  }

  String _errorMessage(http.Response response) {
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map && decoded['error'] is String) {
        return decoded['error'] as String;
      }
    } on FormatException {
      // Fall through to the generic message.
    }
    return 'Errore Lichess (HTTP ${response.statusCode}).';
  }

  Map<String, dynamic> _decodeJsonObject(http.Response response) {
    final decoded = jsonDecode(response.body);
    if (decoded is Map) return decoded.cast<String, dynamic>();
    throw LichessApiException('Risposta Lichess non valida.');
  }

  /// Streams NDJSON lines as decoded JSON objects, skipping keep-alives.
  Stream<Map<String, dynamic>> _streamNdjson(
    String path, {
    String? token,
  }) async* {
    final request = http.Request('GET', _uri(path));
    request.headers.addAll(_headers(token: token, ndjson: true));
    final http.StreamedResponse response;
    try {
      response = await _client.send(request).timeout(timeout);
    } on TimeoutException {
      throw LichessApiException('Timeout di rete, riprova.');
    } on http.ClientException catch (error) {
      throw LichessApiException('Errore di rete: ${error.message}');
    }
    if (response.statusCode == 429) {
      throw LichessApiException(
        'Troppe richieste a Lichess, riprova tra un minuto.',
        statusCode: 429,
      );
    }
    if (response.statusCode >= 400) {
      final body = await response.stream.bytesToString();
      throw LichessApiException(
        'Errore Lichess (HTTP ${response.statusCode}): $body',
        statusCode: response.statusCode,
      );
    }
    final lines = response.stream
        .transform(utf8.decoder)
        .transform(const LineSplitter());
    await for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      final decoded = jsonDecode(trimmed);
      if (decoded is Map) yield decoded.cast<String, dynamic>();
    }
  }

  // ---- TV -----------------------------------------------------------------

  Future<List<TvChannel>> tvChannels() async {
    final json = await _getJson('/api/tv/channels');
    return TvChannel.listFromJson(json);
  }

  /// Live feed for one TV channel. Emits a featured event whenever the
  /// featured game changes, then fen events as moves are played. Note the
  /// anti-cheating delay: the feed trails the real game by a few moves, so
  /// clocks are approximate.
  Stream<TvEvent> tvFeed(String channel) {
    return _streamNdjson('/api/tv/${Uri.encodeComponent(channel)}/feed')
        .map(TvEvent.fromJson)
        .where((event) => event != null)
        .cast<TvEvent>();
  }

  // ---- Puzzles --------------------------------------------------------------

  Future<PuzzleData> dailyPuzzle() async {
    final json = await _getJson('/api/puzzle/daily');
    return PuzzleData.fromJson(json);
  }

  /// A new random puzzle. Works anonymously (difficulty around 1500);
  /// with a token it avoids puzzles the user has already seen.
  Future<PuzzleData> nextPuzzle({String? token}) async {
    final json = await _getJson('/api/puzzle/next', token: token);
    return PuzzleData.fromJson(json);
  }

  // ---- Account / OAuth --------------------------------------------------------

  Future<AccountInfo> account(String token) async {
    final json = await _getJson('/api/account', token: token);
    return AccountInfo.fromJson(json);
  }

  /// Exchanges an OAuth authorization code (+ PKCE verifier) for a token.
  Future<String> exchangeOAuthCode({
    required String clientId,
    required String code,
    required String codeVerifier,
    required String redirectUri,
  }) async {
    final response = await _send(
      () => _client.post(
        _uri('/api/token'),
        headers: _headers(),
        body: {
          'grant_type': 'authorization_code',
          'code': code,
          'code_verifier': codeVerifier,
          'redirect_uri': redirectUri,
          'client_id': clientId,
        },
      ),
    );
    final json = _decodeJsonObject(response);
    final token = json['access_token'];
    if (token is! String || token.isEmpty) {
      throw LichessApiException('Token non ricevuto da Lichess.');
    }
    return token;
  }

  Future<void> revokeToken(String token) async {
    await _send(
      () => _client.delete(_uri('/api/token'), headers: _headers(token: token)),
    );
  }

  // ---- Board API --------------------------------------------------------------

  /// Incoming events (gameStart, gameFinish, challenges) as NDJSON.
  Stream<IncomingEvent> incomingEvents(String token) {
    return _streamNdjson('/api/stream/event', token: token)
        .map(IncomingEvent.fromJson)
        .where((event) => event != null)
        .cast<IncomingEvent>();
  }

  /// Creates a public seek. The response is streamed and must stay open
  /// for the seek to remain active; cancelling the returned subscription
  /// withdraws the seek. Only rapid/classical/correspondence are allowed
  /// by the Board API for random opponents.
  Stream<void> createSeek({
    required String token,
    required int timeMinutes,
    required int incrementSeconds,
    bool rated = false,
    String color = 'random',
  }) async* {
    final request = http.Request('POST', _uri('/api/board/seek'));
    request.headers.addAll(_headers(token: token));
    request.bodyFields = {
      'rated': rated.toString(),
      'time': timeMinutes.toString(),
      'increment': incrementSeconds.toString(),
      'variant': 'standard',
      'color': color,
    };
    final response = await _client.send(request).timeout(timeout);
    if (response.statusCode >= 400) {
      final body = await response.stream.bytesToString();
      throw LichessApiException(
        'Seek rifiutato (HTTP ${response.statusCode}): $body',
        statusCode: response.statusCode,
      );
    }
    await for (final _ in response.stream) {
      yield null;
    }
  }

  /// Board game stream: first a gameFull event, then gameState events.
  Stream<Map<String, dynamic>> boardGameStream(String token, String gameId) {
    return _streamNdjson(
      '/api/board/game/stream/${Uri.encodeComponent(gameId)}',
      token: token,
    );
  }

  Future<void> boardMove(String token, String gameId, String uci) async {
    await _send(
      () => _client.post(
        _uri(
          '/api/board/game/${Uri.encodeComponent(gameId)}'
          '/move/${Uri.encodeComponent(uci)}',
        ),
        headers: _headers(token: token),
      ),
    );
  }

  Future<void> boardResign(String token, String gameId) async {
    await _send(
      () => _client.post(
        _uri('/api/board/game/${Uri.encodeComponent(gameId)}/resign'),
        headers: _headers(token: token),
      ),
    );
  }

  Future<void> boardAbort(String token, String gameId) async {
    await _send(
      () => _client.post(
        _uri('/api/board/game/${Uri.encodeComponent(gameId)}/abort'),
        headers: _headers(token: token),
      ),
    );
  }

  /// Offers or accepts a draw.
  Future<void> boardDraw(
    String token,
    String gameId, {
    required bool accept,
  }) async {
    await _send(
      () => _client.post(
        _uri(
          '/api/board/game/${Uri.encodeComponent(gameId)}'
          '/draw/${accept ? 'yes' : 'no'}',
        ),
        headers: _headers(token: token),
      ),
    );
  }

  void close() => _client.close();
}
