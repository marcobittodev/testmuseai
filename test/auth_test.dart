import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:knight_tv/services/auth_service.dart';
import 'package:knight_tv/services/lichess_api.dart';

void main() {
  group('PKCE', () {
    test('code challenge is base64url SHA-256 without padding', () {
      // RFC 7636 appendix B test vector.
      const verifier = 'dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk';
      expect(
        AuthService.codeChallengeFor(verifier),
        'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM',
      );
    });

    test('beginLogin builds a Lichess OAuth URL', () {
      final auth = AuthService(
        api: LichessApi(
          client: MockClient((_) async => http.Response('', 200)),
        ),
        store: InMemoryTokenStore(),
        random: Random(42),
      );
      final url = auth.beginLogin();
      expect(url.host, 'lichess.org');
      expect(url.path, '/oauth');
      expect(url.queryParameters['response_type'], 'code');
      expect(url.queryParameters['client_id'], AuthService.clientId);
      expect(url.queryParameters['redirect_uri'], AuthService.redirectUri);
      expect(url.queryParameters['code_challenge_method'], 'S256');
      expect(url.queryParameters['scope'], 'board:play');
      expect(url.queryParameters['code_challenge'], isNotEmpty);
      expect(auth.hasPendingLogin, isTrue);
    });
  });

  group('login flow with mock token endpoint', () {
    test('exchanges code, stores token, loads account', () async {
      late http.Request tokenRequest;
      final api = LichessApi(
        client: MockClient((request) async {
          if (request.url.path == '/api/token') {
            tokenRequest = request;
            return http.Response(
              jsonEncode({'access_token': 'tok_123', 'token_type': 'Bearer'}),
              200,
            );
          }
          if (request.url.path == '/api/account') {
            expect(request.headers['Authorization'], 'Bearer tok_123');
            return http.Response(
              jsonEncode({'id': 'marco', 'username': 'Marco'}),
              200,
            );
          }
          return http.Response('not found', 404);
        }),
      );
      final store = InMemoryTokenStore();
      final auth = AuthService(api: api, store: store, random: Random(7));
      final url = auth.beginLogin();
      final state = url.queryParameters['state'];
      final account = await auth.completeLogin(
        'knighttv://oauth?code=authcode&state=$state',
      );
      expect(account.username, 'Marco');
      expect(await store.read(), 'tok_123');
      expect(tokenRequest.bodyFields['grant_type'], 'authorization_code');
      expect(tokenRequest.bodyFields['code'], 'authcode');
      expect(tokenRequest.bodyFields['code_verifier'], isNotEmpty);
      expect(
        AuthService.codeChallengeFor(tokenRequest.bodyFields['code_verifier']!),
        url.queryParameters['code_challenge'],
      );
      expect(auth.hasPendingLogin, isFalse);
    });

    test('state mismatch is rejected', () async {
      final auth = AuthService(
        api: LichessApi(
          client: MockClient((_) async => http.Response('', 200)),
        ),
        store: InMemoryTokenStore(),
        random: Random(1),
      );
      auth.beginLogin();
      await expectLater(
        auth.completeLogin('knighttv://oauth?code=x&state=wrong'),
        throwsA(isA<LichessApiException>()),
      );
    });

    test('completeLogin without beginLogin throws', () async {
      final auth = AuthService(
        api: LichessApi(
          client: MockClient((_) async => http.Response('', 200)),
        ),
        store: InMemoryTokenStore(),
      );
      await expectLater(auth.completeLogin('code'), throwsStateError);
    });

    test('expired token clears storage and reports logged out', () async {
      final store = InMemoryTokenStore();
      await store.write('old-token');
      final auth = AuthService(
        api: LichessApi(
          client: MockClient((_) async => http.Response('nope', 401)),
        ),
        store: store,
      );
      expect(await auth.currentAccount(), isNull);
      expect(await store.read(), isNull);
    });

    test('logout deletes and revokes token', () async {
      var revoked = false;
      final store = InMemoryTokenStore();
      await store.write('tok');
      final auth = AuthService(
        api: LichessApi(
          client: MockClient((request) async {
            if (request.method == 'DELETE') revoked = true;
            return http.Response('{}', 200);
          }),
        ),
        store: store,
      );
      await auth.logout();
      expect(await store.read(), isNull);
      expect(revoked, isTrue);
    });
  });
}
