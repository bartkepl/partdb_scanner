import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../models/part.dart';
import '../models/api_exception.dart';
import 'oauth_service.dart';

class ApiService extends ChangeNotifier {
  String baseUrl = '';
  String token = '';
  double zoomLevel = 2.0;
  bool sunmiEnabled = true;
  bool niimbotEnabled = true;
  String locale = 'en';

  /// 'token' (manually entered API token) or 'oauth' (Part-DB 2.15+ OAuth2 login).
  String authMethod = 'token';
  String refreshToken = '';
  DateTime? tokenExpiry;
  String oauthClientId = '';

  /// Scopes the cached [oauthClientId] was registered with; a client
  /// registered for other scopes cannot be reused (see OAuthService.scope).
  String oauthClientScope = '';

  final _secureStorage = const FlutterSecureStorage();
  final OAuthService _oauthService;
  final http.Client _client;

  /// In-flight OAuth refresh, shared by concurrent requests (see ADR-002).
  Future<void>? _refreshInFlight;

  ApiService({http.Client? client}) : this._(client ?? http.Client());

  ApiService._(http.Client client)
      : _client = client,
        _oauthService = OAuthService(client: client);

  Future<void> loadConfig() async {
    final url = await _secureStorage.read(key: 'partdb_base_url');
    final t = await _secureStorage.read(key: 'partdb_token');
    final zoom = await _secureStorage.read(key: 'camera_zoom');
    final sunmi = await _secureStorage.read(key: 'printer_sunmi_enabled');
    final niimbot = await _secureStorage.read(key: 'printer_niimbot_enabled');
    final loc = await _secureStorage.read(key: 'app_locale');
    final method = await _secureStorage.read(key: 'partdb_auth_method');
    final rt = await _secureStorage.read(key: 'partdb_refresh_token');
    final expiry = await _secureStorage.read(key: 'partdb_token_expiry');
    final clientId = await _secureStorage.read(key: 'partdb_oauth_client_id');
    final clientScope = await _secureStorage.read(key: 'partdb_oauth_client_scope');

    baseUrl = url ?? '';
    token = t ?? '';
    zoomLevel = double.tryParse(zoom ?? '2.0') ?? 2.0;
    sunmiEnabled = sunmi != 'false';
    niimbotEnabled = niimbot != 'false';
    locale = loc ?? 'en';
    authMethod = method ?? 'token';
    refreshToken = rt ?? '';
    tokenExpiry = expiry != null ? DateTime.tryParse(expiry) : null;
    oauthClientId = clientId ?? '';
    oauthClientScope = clientScope ?? '';
  }

  /// Saves the server URL and a manually entered API token, switching the
  /// app to token authentication (persisted, so it survives a restart).
  Future<void> saveConfig(String url, String t) async {
    await saveServerUrl(url);
    await _clearOAuthSession(clearClientId: false);
    await _secureStorage.write(key: 'partdb_token', value: t);
    await _secureStorage.write(key: 'partdb_auth_method', value: 'token');
    token = t;
    authMethod = 'token';
    notifyListeners();
  }

  /// Saves only the server URL. Switching to a different server drops the
  /// OAuth session and the cached client_id, which belong to the old server.
  Future<void> saveServerUrl(String url) async {
    final serverChanged = baseUrl.isNotEmpty && url != baseUrl;
    await _secureStorage.write(key: 'partdb_base_url', value: url);
    baseUrl = url;
    if (serverChanged) {
      await _clearOAuthSession(clearClientId: true);
      _defaultAttachmentTypeIri = null;
    }
    notifyListeners();
  }

  /// Persists a new OAuth2 session obtained via [OAuthService].
  Future<void> saveOAuthSession({
    required String accessToken,
    required String refreshToken,
    required DateTime expiry,
    required String clientId,
    String? clientScope,
  }) async {
    await _secureStorage.write(key: 'partdb_token', value: accessToken);
    await _secureStorage.write(key: 'partdb_refresh_token', value: refreshToken);
    await _secureStorage.write(key: 'partdb_token_expiry', value: expiry.toIso8601String());
    await _secureStorage.write(key: 'partdb_oauth_client_id', value: clientId);
    await _secureStorage.write(key: 'partdb_auth_method', value: 'oauth');
    if (clientScope != null) {
      await _secureStorage.write(key: 'partdb_oauth_client_scope', value: clientScope);
      oauthClientScope = clientScope;
    }

    token = accessToken;
    this.refreshToken = refreshToken;
    tokenExpiry = expiry;
    oauthClientId = clientId;
    authMethod = 'oauth';
    notifyListeners();
  }

  /// Logs out of the current session (OAuth or token) but keeps the cached
  /// OAuth client_id so re-login doesn't need re-registration.
  Future<void> clearAuth() async {
    await _clearOAuthSession(clearClientId: false);
    await _secureStorage.write(key: 'partdb_auth_method', value: 'token');
    authMethod = 'token';
    notifyListeners();
  }

  Future<void> _clearOAuthSession({required bool clearClientId}) async {
    await _secureStorage.delete(key: 'partdb_token');
    await _secureStorage.delete(key: 'partdb_refresh_token');
    await _secureStorage.delete(key: 'partdb_token_expiry');
    token = '';
    refreshToken = '';
    tokenExpiry = null;
    if (clearClientId) {
      await _secureStorage.delete(key: 'partdb_oauth_client_id');
      await _secureStorage.delete(key: 'partdb_oauth_client_scope');
      oauthClientId = '';
      oauthClientScope = '';
    }
  }

  /// Refreshes the OAuth access token if it's missing or about to expire.
  Future<void> _ensureFreshToken({bool force = false}) async {
    if (authMethod != 'oauth') return;
    final expiry = tokenExpiry;
    final needsRefresh = force ||
        token.isEmpty ||
        expiry == null ||
        DateTime.now().isAfter(expiry.subtract(const Duration(seconds: 60)));
    if (!needsRefresh) return;

    // Refresh tokens rotate: a second parallel refresh would use an already
    // consumed token and fail, so all callers wait for the same refresh.
    final inFlight = _refreshInFlight ??= _doRefresh();
    try {
      await inFlight;
    } finally {
      if (identical(_refreshInFlight, inFlight)) _refreshInFlight = null;
    }
  }

  Future<void> _doRefresh() async {
    try {
      final result = await _oauthService.refresh(baseUrl, oauthClientId, refreshToken);
      await saveOAuthSession(
        accessToken: result.accessToken,
        refreshToken: result.refreshToken,
        expiry: result.expiresAt,
        clientId: oauthClientId,
      );
    } on ApiException catch (e) {
      // Only a rejected refresh token ends the session. Network problems
      // (timeouts, no Wi-Fi) are rethrown and the session is kept.
      if (e.statusCode == 400 || e.statusCode == 401) {
        await clearAuth();
        throw const ApiException(401, 'OAuth session expired, please log in again');
      }
      rethrow;
    }
  }

  Future<void> saveZoomLevel(double zoom) async {
    await _secureStorage.write(key: 'camera_zoom', value: zoom.toString());
    zoomLevel = zoom;
    notifyListeners();
  }

  Future<void> saveSunmiEnabled(bool enabled) async {
    await _secureStorage.write(key: 'printer_sunmi_enabled', value: enabled.toString());
    sunmiEnabled = enabled;
    notifyListeners();
  }

  Future<void> saveNiimbotEnabled(bool enabled) async {
    await _secureStorage.write(key: 'printer_niimbot_enabled', value: enabled.toString());
    niimbotEnabled = enabled;
    notifyListeners();
  }

  Future<void> saveLocale(String newLocale) async {
    await _secureStorage.write(key: 'app_locale', value: newLocale);
    locale = newLocale;
    notifyListeners();
  }

  Future<void> clearToken() async {
    await _secureStorage.delete(key: 'partdb_token');
    token = '';
    notifyListeners();
  }

  // JSON-LD is requested explicitly: plain JSON collections carry no
  // pagination links, which silently truncated every list to one page (ADR-001).
  Map<String, String> _headers({String contentType = 'application/json'}) {
    final headers = {
      'Content-Type': contentType,
      'Accept': 'application/ld+json',
    };
    if (token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    return headers;
  }

  String _join(String path) {
    if (baseUrl.endsWith('/')) {
      return '$baseUrl${path.startsWith('/') ? path.substring(1) : path}';
    } else {
      return '$baseUrl$path';
    }
  }

  static const _timeout = Duration(seconds: 10);

  /// Sends a request with a fresh token; on 401 in OAuth mode refreshes the
  /// token once and retries (the token may have been revoked server-side).
  Future<http.Response> _send(
    Future<http.Response> Function() request, {
    Duration timeout = _timeout,
  }) async {
    await _ensureFreshToken();
    var r = await request().timeout(
      timeout,
      onTimeout: () => throw TimeoutException('No server response (timeout ${timeout.inSeconds}s)'),
    );
    if (r.statusCode == 401 && authMethod == 'oauth') {
      await _ensureFreshToken(force: true);
      r = await request().timeout(
        timeout,
        onTimeout: () => throw TimeoutException('No server response (timeout ${timeout.inSeconds}s)'),
      );
    }
    return r;
  }

  Future<http.Response> _get(Uri uri) =>
      _send(() => _client.get(uri, headers: _headers()));

  Future<http.Response> _patch(Uri uri, Map<String, dynamic> body) => _send(() => _client.patch(
        uri,
        headers: _headers(contentType: 'application/merge-patch+json'),
        body: json.encode(body),
      ));

  Future<http.Response> _post(Uri uri, Map<String, dynamic> body,
          {Duration timeout = _timeout}) =>
      _send(
        () => _client.post(
          uri,
          headers: _headers(contentType: 'application/ld+json'),
          body: json.encode(body),
        ),
        timeout: timeout,
      );

  /// Wyciąga czytelny opis błędu z odpowiedzi PartDB (hydra:description / violations / detail).
  String _extractError(http.Response r, String fallback) {
    try {
      final decoded = json.decode(r.body);
      if (decoded is Map) {
        final violations = decoded['violations'];
        if (violations is List && violations.isNotEmpty) {
          return violations
              .map((v) => '${v['propertyPath']}: ${v['message']}')
              .join(', ');
        }
        for (final key in ['hydra:description', 'description', 'detail', 'title', 'hydra:title']) {
          final v = decoded[key]?.toString();
          if (v != null && v.isNotEmpty) return v;
        }
      }
    } catch (_) {}
    return '$fallback (${r.statusCode})';
  }

  /// Fetches every page of a Hydra collection. Handles both prefixed
  /// (`hydra:member`) and unprefixed (`member`) JSON-LD output.
  Future<List<Map<String, dynamic>>> _fetchPaged(
    String path, {
    required String errorLabel,
    int maxItems = 20000,
  }) async {
    final List<Map<String, dynamic>> all = [];
    String? nextUrl = _join(path);

    while (nextUrl != null && all.length < maxItems) {
      final r = await _get(Uri.parse(nextUrl));
      if (r.statusCode != 200) {
        throw ApiException(r.statusCode, _extractError(r, errorLabel));
      }
      final decoded = json.decode(r.body);
      if (decoded is List) {
        all.addAll(decoded.whereType<Map>().map((m) => Map<String, dynamic>.from(m)));
        break;
      }
      if (decoded is! Map) break;
      final members = decoded['hydra:member'] ?? decoded['member'];
      if (members is List) {
        all.addAll(members.whereType<Map>().map((m) => Map<String, dynamic>.from(m)));
      }
      final view = decoded['hydra:view'] ?? decoded['view'];
      final next = view is Map ? (view['hydra:next'] ?? view['next'])?.toString() : null;
      nextUrl = next != null ? _absolute(next) : null;
    }
    return all;
  }

  /// `hydra:next` is a root-relative path; the base URL may contain a
  /// subdirectory (e.g. https://host/partdb) which the path already includes.
  String _absolute(String pathOrUrl) => Uri.parse(baseUrl).resolve(pathOrUrl).toString();

  /// Checks that the current credentials can read the API. Works for API
  /// tokens and OAuth tokens alike — `/api/tokens/current` only knows API
  /// tokens and answers 403 for OAuth-issued ones.
  Future<void> verifyAccess() async {
    final r = await _get(Uri.parse(_join('/api/parts?itemsPerPage=1')));
    if (r.statusCode != 200) {
      throw ApiException(r.statusCode, _extractError(r, 'Access check failed'));
    }
  }

  /// Claims of the OAuth access token (a JWT, not verified — display only):
  /// `sub` is the Part-DB username, `scopes` the granted scopes.
  Map<String, dynamic> get oauthTokenClaims {
    if (authMethod != 'oauth') return const {};
    return decodeJwtClaims(token);
  }

  @visibleForTesting
  static Map<String, dynamic> decodeJwtClaims(String jwt) {
    final parts = jwt.split('.');
    if (parts.length != 3) return const {};
    try {
      final payload = utf8.decode(base64Url.decode(base64Url.normalize(parts[1])));
      final decoded = json.decode(payload);
      return decoded is Map<String, dynamic> ? decoded : const {};
    } catch (_) {
      return const {};
    }
  }

  Future<Map<String, dynamic>> getCurrentTokenInfo() async {
    final r = await _get(Uri.parse(_join('/api/tokens/current')));
    if (r.statusCode == 200) {
      return json.decode(r.body) as Map<String, dynamic>;
    } else {
      throw ApiException(r.statusCode, 'Token verification error (${r.statusCode})');
    }
  }

  Future<Part> findPartByIPN(String ipn) async {
    final members = await _fetchPaged(
      '/api/parts?ipn=${Uri.encodeQueryComponent(ipn)}',
      errorLabel: 'IPN search error',
      maxItems: 1,
    );
    if (members.isEmpty) throw ApiException(404, 'Part not found: IPN=$ipn');
    return Part.fromJson(members.first);
  }

  Future<List<Part>> fetchAllParts() async {
    final members = await _fetchPaged('/api/parts?itemsPerPage=100', errorLabel: 'Fetch parts error');
    return members.map(Part.fromJson).toList();
  }

  /// Parts with a minimum stock set — the only candidates for "low stock".
  Future<List<Part>> fetchPartsWithMinAmount() async {
    final members = await _fetchPaged(
      '/api/parts?${Uri.encodeQueryComponent('minamount[gt]')}=0&itemsPerPage=100',
      errorLabel: 'Fetch parts error',
    );
    return members.map(Part.fromJson).toList();
  }

  /// Server-side text search (substring) over name, IPN, MPN and description.
  /// Part-DB's LikeFilter matches exactly unless `%` wildcards are used.
  Future<List<Part>> searchParts(String query) async {
    final pattern = Uri.encodeQueryComponent('%$query%');
    const fields = ['name', 'ipn', 'manufacturer_product_number', 'description'];
    final results = await Future.wait(fields.map((f) => _fetchPaged(
          '/api/parts?$f=$pattern&itemsPerPage=100',
          errorLabel: 'Search error',
          maxItems: 300,
        )));

    final seen = <int>{};
    final parts = <Part>[];
    for (final list in results) {
      for (final m in list) {
        final p = Part.fromJson(m);
        if (seen.add(p.id)) parts.add(p);
      }
    }
    return parts;
  }

  /// Matches parameter names. Collection responses include parameter names
  /// (but not values), so this needs no per-part requests.
  Future<List<Part>> searchByParameterName(String query) async {
    final q = query.toLowerCase();
    final all = await fetchAllParts();
    return all
        .where((p) => p.parameters.any((param) => param.name.toLowerCase().contains(q)))
        .toList();
  }

  Future<PartLot> patchPartLot(
    int lotId,
    double newAmount, {
    String? note,
    String existingComment = '',
    bool stocktake = false,
  }) async {
    final body = <String, dynamic>{'amount': newAmount};
    if (note != null && note.isNotEmpty) {
      body['comment'] = appendLotNote(existingComment, note);
    }
    if (stocktake) {
      body['last_stocktake_at'] = DateTime.now().toUtc().toIso8601String();
    }

    final r = await _patch(Uri.parse(_join('/api/part_lots/$lotId')), body);

    if (r.statusCode == 200) {
      return PartLot.fromJson(Map<String, dynamic>.from(json.decode(r.body)));
    } else {
      throw ApiException(r.statusCode, _extractError(r, 'Stock save error'));
    }
  }

  /// Prepends a dated entry to a lot's comment instead of overwriting it
  /// (Part-DB has no API for event-log comments, see ADR-004).
  @visibleForTesting
  static String appendLotNote(String existing, String note, {DateTime? now}) {
    final d = (now ?? DateTime.now()).toLocal();
    final date = '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    final entry = '[$date] $note';
    return existing.trim().isEmpty ? entry : '$entry\n${existing.trim()}';
  }

  /// Writes the parameter's value to the field it came from
  /// (`value_text` or `value_typical`), see [PartParameter.editableField].
  Future<void> patchPartParameter(PartParameter param, String newValue) async {
    final field = param.editableField;
    if (field == null) {
      throw const ApiException(0, 'This parameter is a range and can only be edited in Part-DB');
    }
    final dynamic value;
    if (field == 'value_typical') {
      final trimmed = newValue.trim();
      if (trimmed.isEmpty) {
        value = null;
      } else {
        final parsed = double.tryParse(trimmed.replaceAll(',', '.'));
        if (parsed == null) throw ApiException(0, 'Not a number: $newValue');
        value = parsed;
      }
    } else {
      value = newValue;
    }

    final r = await _patch(Uri.parse(_join('/api/parameters/${param.id}')), {field: value});
    if (r.statusCode != 200) {
      throw ApiException(r.statusCode, _extractError(r, 'Parameter save error'));
    }
  }

  Future<void> patchPartIPN(int partId, String newIpn) async {
    final r = await _patch(Uri.parse(_join('/api/parts/$partId')), {'ipn': newIpn});
    if (r.statusCode != 200) {
      throw ApiException(r.statusCode, _extractError(r, 'IPN save error'));
    }
  }

  Future<List<PartCategory>> fetchCategories() async {
    final members = await _fetchPaged('/api/categories?itemsPerPage=200', errorLabel: 'Fetch categories error');
    return members.map(PartCategory.fromJson).toList();
  }

  /// Full part including parameter values, category and manufacturer.
  Future<Part> fetchPartById(int partId) async {
    final r = await _get(Uri.parse(_join('/api/parts/$partId')));
    if (r.statusCode == 200) {
      return Part.fromJson(Map<String, dynamic>.from(json.decode(r.body)));
    } else {
      throw ApiException(r.statusCode, _extractError(r, 'Fetch part error'));
    }
  }

  Future<List<Part>> fetchPartsNeedingReview() async {
    final members = await _fetchPaged(
      '/api/parts?needs_review=true&itemsPerPage=100',
      errorLabel: 'Fetch review parts error',
    );
    return members.map(Part.fromJson).toList();
  }

  Future<List<StorageLocation>> fetchStorageLocations() async {
    final members = await _fetchPaged(
      '/api/storage_locations?itemsPerPage=200',
      errorLabel: 'Fetch locations error',
    );
    return members.map(StorageLocation.fromJson).toList();
  }

  Future<void> patchPartNeedsReview(int partId, bool value) async {
    final r = await _patch(Uri.parse(_join('/api/parts/$partId')), {'needs_review': value});
    if (r.statusCode != 200) {
      throw ApiException(r.statusCode, _extractError(r, 'Save needs_review error'));
    }
  }

  Future<void> patchPartLotStorageLocation(int lotId, String locationIri) async {
    final r = await _patch(
      Uri.parse(_join('/api/part_lots/$lotId')),
      {'storage_location': locationIri},
    );
    if (r.statusCode != 200) {
      throw ApiException(r.statusCode, _extractError(r, 'Save lot location error'));
    }
  }

  Future<void> patchPartLotAmount(int lotId, double amount) async {
    final r = await _patch(Uri.parse(_join('/api/part_lots/$lotId')), {'amount': amount});
    if (r.statusCode != 200) {
      throw ApiException(r.statusCode, _extractError(r, 'Save lot amount error'));
    }
  }

  /// Tworzy nowy lot w 2 krokach: POST (bez storage_location), potem PATCH z lokalizacją.
  Future<PartLot> createPartLot(int partId, double amount, String locationIri) async {
    final postR = await _post(
      Uri.parse(_join('/api/part_lots')),
      {'part': '/api/parts/$partId', 'amount': amount},
    );
    if (postR.statusCode != 201) {
      throw ApiException(postR.statusCode, _extractError(postR, 'Create lot error'));
    }
    final created = PartLot.fromJson(Map<String, dynamic>.from(json.decode(postR.body)));

    await patchPartLotStorageLocation(created.id, locationIri);
    return created;
  }

  /// Cached IRI pierwszego dostępnego typu załącznika.
  String? _defaultAttachmentTypeIri;

  Future<String?> _getDefaultAttachmentTypeIri() async {
    if (_defaultAttachmentTypeIri != null) return _defaultAttachmentTypeIri;
    try {
      final members = await _fetchPaged(
        '/api/attachment_types?itemsPerPage=1',
        errorLabel: 'Fetch attachment types error',
        maxItems: 1,
      );
      if (members.isNotEmpty) {
        final first = members.first;
        _defaultAttachmentTypeIri =
            first['@id']?.toString() ?? '/api/attachment_types/${first['id']}';
      }
    } catch (_) {
      // handled by the caller — attachment_type is required by the server
    }
    return _defaultAttachmentTypeIri;
  }

  /// Uploads an image as a part attachment. Part-DB expects the file in an
  /// `upload` object (AttachmentUpload DTO) and requires an attachment type.
  Future<void> uploadAttachment(int partId, Uint8List imageBytes, String filename) async {
    final mimeType = filename.toLowerCase().endsWith('.png') ? 'image/png' : 'image/jpeg';
    final attachmentTypeIri = await _getDefaultAttachmentTypeIri();
    if (attachmentTypeIri == null) {
      throw const ApiException(0, 'No attachment type defined in Part-DB');
    }

    final r = await _post(
      Uri.parse(_join('/api/attachments')),
      {
        'name': filename,
        'element': '/api/parts/$partId',
        'attachment_type': attachmentTypeIri,
        'upload': {
          'data': 'data:$mimeType;base64,${base64Encode(imageBytes)}',
          'filename': filename,
          'private': false,
          'becomePreviewIfEmpty': true,
        },
      },
      timeout: const Duration(seconds: 30),
    );

    if (r.statusCode != 201 && r.statusCode != 200) {
      throw ApiException(r.statusCode, _extractError(r, 'Upload attachment error'));
    }
  }
}

class PartCategory {
  final int id;
  final String name;
  final String iri;
  final String? parentIri;

  const PartCategory({
    required this.id,
    required this.name,
    required this.iri,
    this.parentIri,
  });

  factory PartCategory.fromJson(Map<String, dynamic> json) {
    final id = (json['id'] is int) ? json['id'] : int.tryParse(json['id']?.toString() ?? '0') ?? 0;
    final parent = json['parent'];
    String? parentIri;
    if (parent is String && parent.startsWith('/api/')) {
      parentIri = parent;
    } else if (parent is Map) {
      parentIri = parent['@id']?.toString();
    }
    return PartCategory(
      id: id,
      name: json['name']?.toString() ?? '',
      iri: json['@id']?.toString() ?? '/api/categories/$id',
      parentIri: parentIri,
    );
  }
}
