import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:partdb_scanner/services/api_service.dart';

Map<String, dynamic> _part(int id) => {'id': id, 'name': 'Part $id', 'partLots': [], 'parameters': []};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('follows hydra:next across pages and requests JSON-LD', () async {
    final requested = <Uri>[];
    final client = MockClient((req) async {
      requested.add(req.url);
      expect(req.headers['Accept'], 'application/ld+json');
      expect(req.headers['Authorization'], 'Bearer tok');
      final page = int.parse(req.url.queryParameters['page'] ?? '1');
      return http.Response(
        json.encode({
          'hydra:member': [_part(page * 10 + 1), _part(page * 10 + 2)],
          'hydra:view': {
            if (page < 3) 'hydra:next': '/partdb/api/parts?itemsPerPage=100&page=${page + 1}',
          },
        }),
        200,
      );
    });

    final api = ApiService(client: client)
      ..baseUrl = 'https://example.com/partdb'
      ..token = 'tok';
    final parts = await api.fetchAllParts();

    expect(parts.length, 6);
    expect(requested.length, 3);
    // next links are root-relative and must not duplicate the subdirectory
    expect(requested.last.toString(), 'https://example.com/partdb/api/parts?itemsPerPage=100&page=3');
  });

  test('supports unprefixed JSON-LD (member / view.next)', () async {
    var calls = 0;
    final client = MockClient((req) async {
      calls++;
      return http.Response(
        json.encode({
          'member': [_part(calls)],
          'view': {if (calls == 1) 'next': '/api/parts?page=2'},
        }),
        200,
      );
    });
    final api = ApiService(client: client)..baseUrl = 'https://example.com';
    expect((await api.fetchAllParts()).length, 2);
  });

  test('searchParts uses LIKE wildcards on several fields and deduplicates', () async {
    final queried = <String>[];
    final client = MockClient((req) async {
      final field = req.url.queryParameters.keys.firstWhere((k) => k != 'itemsPerPage');
      queried.add('$field=${req.url.queryParameters[field]}');
      // part 1 matches both name and description
      final members = field == 'name' || field == 'description' ? [_part(1)] : <Map>[];
      return http.Response(json.encode({'hydra:member': members, 'hydra:view': {}}), 200);
    });
    final api = ApiService(client: client)..baseUrl = 'https://example.com';

    final parts = await api.searchParts('BC547');

    expect(parts.map((p) => p.id), [1]);
    expect(queried, containsAll(['name=%BC547%', 'ipn=%BC547%', 'description=%BC547%']));
  });

  test('stock note is appended to lot comment, never written to description', () async {
    late Map<String, dynamic> body;
    final client = MockClient((req) async {
      body = json.decode(req.body) as Map<String, dynamic>;
      expect(req.url.path, '/api/part_lots/7');
      return http.Response(json.encode({'id': 7, 'amount': body['amount'], 'comment': body['comment']}), 200);
    });
    final api = ApiService(client: client)..baseUrl = 'https://example.com';

    await api.patchPartLot(7, 2.5, note: 'TME', existingComment: 'Keep me', stocktake: true);

    expect(body['amount'], 2.5);
    expect(body.containsKey('description'), isFalse);
    expect(body['comment'], endsWith('TME\nKeep me'));
    expect(body['last_stocktake_at'], isNotNull);
  });

  group('OAuth refresh', () {
    ApiService oauthApi(http.Client client) => ApiService(client: client)
      ..baseUrl = 'https://example.com'
      ..authMethod = 'oauth'
      ..oauthClientId = 'cid'
      ..refreshToken = 'rt1'
      ..token = 'old'
      ..tokenExpiry = DateTime.now().subtract(const Duration(minutes: 1));

    test('parallel requests share a single refresh (rotating refresh tokens)', () async {
      var refreshCalls = 0;
      final client = MockClient((req) async {
        if (req.url.path == '/oauth/token') {
          refreshCalls++;
          // a rotated refresh token can be used only once
          if (req.bodyFields['refresh_token'] != 'rt1') return http.Response('{"error":"invalid_grant"}', 400);
          await Future<void>.delayed(const Duration(milliseconds: 20));
          return http.Response(
            json.encode({'access_token': 'new', 'refresh_token': 'rt2', 'expires_in': 3600}),
            200,
          );
        }
        expect(req.headers['Authorization'], 'Bearer new');
        return http.Response(json.encode({'id': 1, 'name': 'x'}), 200);
      });
      final api = oauthApi(client);

      await Future.wait([api.fetchPartById(1), api.fetchPartById(1), api.fetchPartById(1)]);

      expect(refreshCalls, 1);
      expect(api.authMethod, 'oauth');
      expect(api.refreshToken, 'rt2');
    });

    test('network error during refresh keeps the session', () async {
      final client = MockClient((req) async => throw http.ClientException('offline'));
      final api = oauthApi(client);

      await expectLater(api.fetchPartById(1), throwsA(isA<http.ClientException>()));

      expect(api.authMethod, 'oauth');
      expect(api.refreshToken, 'rt1');
    });

    test('rejected refresh token ends the session', () async {
      final client = MockClient((req) async => http.Response('{"error":"invalid_grant"}', 400));
      final api = oauthApi(client);

      await expectLater(api.fetchPartById(1), throwsA(isA<Exception>()));

      expect(api.authMethod, 'token');
      expect(api.refreshToken, '');
    });
  });

  test('saveConfig persists token mode so it survives a restart', () async {
    FlutterSecureStorage.setMockInitialValues({'partdb_auth_method': 'oauth', 'partdb_refresh_token': 'rt'});
    final api = ApiService();
    await api.loadConfig();
    await api.saveConfig('https://example.com', 'tcp_abc');

    final restarted = ApiService();
    await restarted.loadConfig();
    expect(restarted.authMethod, 'token');
    expect(restarted.token, 'tcp_abc');
    expect(restarted.refreshToken, '');
  });

  test('decodeJwtClaims reads the OAuth user and scopes', () {
    String b64(Object o) => base64Url.encode(utf8.encode(json.encode(o))).replaceAll('=', '');
    final jwt = '${b64({'alg': 'RS256'})}.${b64({'sub': 'bart', 'scopes': ['edit']})}.sig';

    final claims = ApiService.decodeJwtClaims(jwt);

    expect(claims['sub'], 'bart');
    expect(claims['scopes'], ['edit']);
    expect(ApiService.decodeJwtClaims('tcp_not_a_jwt'), isEmpty);
  });
}
