import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:http/http.dart' as http;
import '../models/api_exception.dart';

/// PKCE OAuth2 client for the Part-DB 2.15+ built-in OAuth server
/// (`/oauth/authorize`, `/oauth/token`, `/oauth/register`).
class OAuthService {
  static const String redirectScheme = 'com.bartkepl.partdbscanner';
  static const String redirectUri = '$redirectScheme:/oauth2redirect';
  // Part-DB maps each OAuth scope to exactly one role (ROLE_API_<SCOPE>),
  // without the lower levels an API token of the same level gets. Reading
  // via the API needs ROLE_API_READ_ONLY, so a token scoped only 'edit'
  // is denied everything - both scopes must be requested. 'full' is not
  // needed and not allowed for self-registered clients (ADR-002).
  static const String scope = 'read_only edit';
  static const _timeout = Duration(seconds: 15);

  final http.Client _client;

  OAuthService({http.Client? client}) : _client = client ?? http.Client();

  String _join(String baseUrl, String path) {
    final trimmed = baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl;
    return '$trimmed$path';
  }

  String _randomUrlSafe(int length) {
    final rand = Random.secure();
    final bytes = List<int>.generate(length, (_) => rand.nextInt(256));
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  String _codeChallenge(String verifier) {
    final digest = sha256.convert(utf8.encode(verifier));
    return base64UrlEncode(digest.bytes).replaceAll('=', '');
  }

  /// Attempts RFC 7591 dynamic client registration. Returns the new
  /// `client_id`, or `null` if the server has DCR disabled/unavailable
  /// (a normal, expected outcome — callers should fall back to asking
  /// the user for a manually-created client ID).
  Future<String?> registerClient(String baseUrl) async {
    try {
      final r = await _client.post(
        Uri.parse(_join(baseUrl, '/oauth/register')),
        headers: {'Content-Type': 'application/json'},
        body: json.encode({
          'client_name': 'Part-DB Scanner',
          'redirect_uris': [redirectUri],
          // Without an explicit scope Part-DB registers the client with
          // 'read_only' only, and the token exchange for 'edit' then fails.
          'scope': scope,
          'grant_types': ['authorization_code', 'refresh_token'],
          'response_types': ['code'],
          'token_endpoint_auth_method': 'none',
        }),
      ).timeout(_timeout);

      if (r.statusCode == 200 || r.statusCode == 201) {
        final decoded = json.decode(r.body);
        if (decoded is Map) {
          return decoded['client_id']?.toString();
        }
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Runs the full authorize + token-exchange flow and returns the new session.
  Future<OAuthTokenResult> authorizeAndExchange(String baseUrl, String clientId) async {
    final verifier = _randomUrlSafe(64);
    final challenge = _codeChallenge(verifier);
    final state = _randomUrlSafe(16);

    final authorizeUrl = Uri.parse(_join(baseUrl, '/oauth/authorize')).replace(queryParameters: {
      'response_type': 'code',
      'client_id': clientId,
      'redirect_uri': redirectUri,
      'scope': scope,
      'code_challenge': challenge,
      'code_challenge_method': 'S256',
      'state': state,
    });

    final String result;
    try {
      result = await FlutterWebAuth2.authenticate(
        url: authorizeUrl.toString(),
        callbackUrlScheme: redirectScheme,
      );
    } catch (e) {
      throw OAuthCancelledException();
    }

    final callback = Uri.parse(result);
    final error = callback.queryParameters['error'];
    if (error != null) {
      throw ApiException(400, 'OAuth: $error');
    }

    final returnedState = callback.queryParameters['state'];
    if (returnedState != state) {
      throw const ApiException(400, 'OAuth: invalid state (possible CSRF)');
    }

    final code = callback.queryParameters['code'];
    if (code == null) {
      throw const ApiException(400, 'OAuth: missing authorization code');
    }

    return _exchangeToken(baseUrl, {
      'grant_type': 'authorization_code',
      'client_id': clientId,
      'code': code,
      'redirect_uri': redirectUri,
      'code_verifier': verifier,
    });
  }

  Future<OAuthTokenResult> refresh(String baseUrl, String clientId, String refreshToken) {
    return _exchangeToken(baseUrl, {
      'grant_type': 'refresh_token',
      'client_id': clientId,
      'refresh_token': refreshToken,
    });
  }

  Future<OAuthTokenResult> _exchangeToken(String baseUrl, Map<String, String> body) async {
    final r = await _client.post(
      Uri.parse(_join(baseUrl, '/oauth/token')),
      body: body,
    ).timeout(_timeout, onTimeout: () => throw TimeoutException('No server response (timeout 15s)'));

    if (r.statusCode != 200) {
      throw ApiException(r.statusCode, 'OAuth token error (${r.statusCode}): ${_describeError(r.body)}');
    }

    final decoded = json.decode(r.body) as Map<String, dynamic>;
    final accessToken = decoded['access_token']?.toString();
    final refreshToken = decoded['refresh_token']?.toString();
    final expiresIn = decoded['expires_in'];
    if (accessToken == null || refreshToken == null) {
      throw const ApiException(400, 'OAuth: incomplete token response');
    }
    final expiresInSeconds = expiresIn is int ? expiresIn : int.tryParse(expiresIn?.toString() ?? '') ?? 3600;

    return OAuthTokenResult(
      accessToken: accessToken,
      refreshToken: refreshToken,
      expiresAt: DateTime.now().add(Duration(seconds: expiresInSeconds)),
    );
  }
}

/// Formats an RFC 6749 error response (`error`, `error_description`, `hint`).
String _describeError(String body) {
  try {
    final decoded = json.decode(body);
    if (decoded is Map) {
      return [decoded['error'], decoded['error_description'], decoded['hint']]
          .whereType<String>()
          .where((s) => s.isNotEmpty)
          .join(' – ');
    }
  } catch (_) {}
  return body.length > 200 ? '${body.substring(0, 200)}…' : body;
}

class OAuthTokenResult {
  final String accessToken;
  final String refreshToken;
  final DateTime expiresAt;

  const OAuthTokenResult({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresAt,
  });
}

/// Thrown when the user dismisses the browser/consent screen without authorizing.
class OAuthCancelledException implements Exception {}
