import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:partdb_scanner/models/api_exception.dart';
import 'package:partdb_scanner/services/oauth_service.dart';

void main() {
  test('dynamic registration requests the edit scope as a public client', () async {
    late Map<String, dynamic> body;
    final client = MockClient((req) async {
      expect(req.url.path, '/oauth/register');
      body = json.decode(req.body) as Map<String, dynamic>;
      return http.Response(json.encode({'client_id': 'abc', 'scope': 'edit'}), 201);
    });

    final id = await OAuthService(client: client).registerClient('https://example.com/');

    expect(id, 'abc');
    // Part-DB defaults self-registered clients to 'read_only' when no scope is
    // sent, and 'edit' alone grants no read access - both are needed.
    expect(body['scope'], 'read_only edit');
    expect(body['redirect_uris'], [OAuthService.redirectUri]);
    expect(body['token_endpoint_auth_method'], 'none');
  });

  test('token errors include the server description', () async {
    final client = MockClient((req) async => http.Response(
          json.encode({'error': 'invalid_scope', 'error_description': 'The requested scope is invalid'}),
          400,
        ));

    await expectLater(
      OAuthService(client: client).refresh('https://example.com', 'cid', 'rt'),
      throwsA(isA<ApiException>()
          .having((e) => e.statusCode, 'statusCode', 400)
          .having((e) => e.message, 'message', contains('invalid_scope'))),
    );
  });
}
