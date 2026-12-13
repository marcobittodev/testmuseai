import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../models/models.dart';
import 'lichess_api.dart';

/// Storage abstraction so auth logic is testable without platform plugins.
abstract interface class TokenStore {
  Future<String?> read();
  Future<void> write(String token);
  Future<void> delete();
}

class SecureTokenStore implements TokenStore {
  SecureTokenStore([FlutterSecureStorage? storage])
    : _storage = storage ?? const FlutterSecureStorage();

  static const String _key = 'lichess_access_token';
  final FlutterSecureStorage _storage;

  @override
  Future<String?> read() => _storage.read(key: _key);

  @override
  Future<void> write(String token) => _storage.write(key: _key, value: token);

  @override
  Future<void> delete() => _storage.delete(key: _key);
}

class InMemoryTokenStore implements TokenStore {
  String? _token;

  @override
  Future<String?> read() async => _token;

  @override
  Future<void> write(String token) async => _token = token;

  @override
  Future<void> delete() async => _token = null;
}

/// OAuth2 Authorization Code + PKCE against Lichess.
///
/// Lichess supports unregistered public clients: no client secret, any
/// unique client id, S256 challenge only, long-lived tokens (~1 year),
/// no refresh tokens. The user authorizes in a browser (TV browser via
/// the deep link, or phone via the QR code shown by the app) and Lichess
/// redirects to [redirectUri] with a `code` that we exchange here.
/// No password ever touches the app.
class AuthService {
  AuthService({required this.api, required this.store, Random? random})
    : _random = random ?? Random.secure();

  final LichessApi api;
  final TokenStore store;
  final Random _random;

  static const String clientId = 'dev.knighttv.app';
  static const String redirectUri = 'knighttv://oauth';
  static const String scope = 'board:play';

  String? _pendingVerifier;
  String? _pendingState;

  String _randomString(int length) {
    const chars =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
    return List.generate(
      length,
      (_) => chars[_random.nextInt(chars.length)],
    ).join();
  }

  static String codeChallengeFor(String verifier) {
    final digest = sha256.convert(utf8.encode(verifier));
    return base64Url.encode(digest.bytes).replaceAll('=', '');
  }

  /// Builds the authorization URL and remembers the PKCE verifier/state
  /// for the matching redirect.
  Uri beginLogin() {
    _pendingVerifier = _randomString(64);
    _pendingState = _randomString(24);
    return Uri.parse('https://lichess.org/oauth').replace(
      queryParameters: {
        'response_type': 'code',
        'client_id': clientId,
        'redirect_uri': redirectUri,
        'code_challenge_method': 'S256',
        'code_challenge': codeChallengeFor(_pendingVerifier!),
        'scope': scope,
        'state': _pendingState!,
      },
    );
  }

  bool get hasPendingLogin => _pendingVerifier != null;

  /// Completes login from the redirect URI (`knighttv://oauth?code=...`)
  /// or from a bare authorization code typed/pasted by the user.
  Future<AccountInfo> completeLogin(String redirectOrCode) async {
    final verifier = _pendingVerifier;
    if (verifier == null) {
      throw StateError('Nessun login in corso: chiama beginLogin() prima.');
    }
    var code = redirectOrCode.trim();
    final uri = Uri.tryParse(code);
    if (uri != null && uri.queryParameters.containsKey('code')) {
      final state = uri.queryParameters['state'];
      if (_pendingState != null && state != null && state != _pendingState) {
        throw LichessApiException('State OAuth non corrispondente.');
      }
      code = uri.queryParameters['code']!;
    }
    if (code.isEmpty) {
      throw LichessApiException('Codice di autorizzazione mancante.');
    }
    final token = await api.exchangeOAuthCode(
      clientId: clientId,
      code: code,
      codeVerifier: verifier,
      redirectUri: redirectUri,
    );
    await store.write(token);
    _pendingVerifier = null;
    _pendingState = null;
    return api.account(token);
  }

  Future<String?> currentToken() => store.read();

  Future<AccountInfo?> currentAccount() async {
    final token = await store.read();
    if (token == null) return null;
    try {
      return await api.account(token);
    } on LichessApiException catch (error) {
      if (error.isUnauthorized) {
        await store.delete();
        return null;
      }
      rethrow;
    }
  }

  Future<void> logout() async {
    final token = await store.read();
    await store.delete();
    if (token != null) {
      try {
        await api.revokeToken(token);
      } on LichessApiException {
        // Token already gone locally; revocation is best-effort.
      }
    }
  }
}
