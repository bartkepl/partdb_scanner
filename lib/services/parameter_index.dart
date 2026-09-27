import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import '../models/part.dart';
import 'api_service.dart';

/// Local cache of parameter values used by the "Value" search mode.
///
/// Part-DB's part collection only returns parameter names, and parameters
/// have no collection endpoint, so values must be read from each part's
/// detail view. Entries are keyed by part id and invalidated when the part's
/// `lastModified` changes, so only the first search is slow (ADR-005).
class ParameterIndex {
  static const _fileName = 'parameter_index.json';
  static const _concurrency = 6;

  static final ParameterIndex instance = ParameterIndex._();
  ParameterIndex._();

  /// partId → (lastModified, "value unit" strings)
  final Map<int, _Entry> _entries = {};
  String _server = '';
  bool _loaded = false;

  Future<File> _file() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/$_fileName');
  }

  Future<void> _load(String server) async {
    if (_loaded && _server == server) return;
    _entries.clear();
    _server = server;
    _loaded = true;
    try {
      final f = await _file();
      if (!await f.exists()) return;
      final decoded = json.decode(await f.readAsString()) as Map<String, dynamic>;
      if (decoded['server'] != server) return;
      final entries = decoded['entries'] as Map<String, dynamic>;
      entries.forEach((k, v) {
        final m = v as Map<String, dynamic>;
        _entries[int.parse(k)] = _Entry(
          m['lastModified'] as String,
          (m['params'] as List).cast<String>(),
        );
      });
    } catch (_) {
      _entries.clear(); // corrupted cache — rebuild
    }
  }

  Future<void> _save() async {
    try {
      final f = await _file();
      await f.writeAsString(json.encode({
        'server': _server,
        'entries': _entries.map((k, e) => MapEntry(
              k.toString(),
              {'lastModified': e.lastModified, 'params': e.params},
            )),
      }));
    } catch (_) {
      // cache is an optimisation only
    }
  }

  /// Returns parts having a parameter value containing [query].
  /// [onProgress] reports (done, total) while missing entries are fetched.
  Future<List<Part>> search(
    ApiService api,
    String query, {
    void Function(int done, int total)? onProgress,
  }) async {
    await _load(api.baseUrl);
    final q = query.toLowerCase();
    final parts = await api.fetchAllParts();
    final withParams = parts.where((p) => p.parameters.isNotEmpty).toList();

    final stale = withParams
        .where((p) => _entries[p.id]?.lastModified != p.lastModified)
        .toList();

    var done = 0;
    try {
      for (var i = 0; i < stale.length; i += _concurrency) {
        final batch = stale.skip(i).take(_concurrency);
        await Future.wait(batch.map((p) async {
          final full = await api.fetchPartById(p.id);
          _entries[p.id] = _Entry(
            p.lastModified,
            full.parameters.map((x) => '${x.value} ${x.unit}'.trim()).toList(),
          );
        }));
        done += batch.length;
        onProgress?.call(done, stale.length);
      }
      final ids = parts.map((p) => p.id).toSet();
      _entries.removeWhere((id, _) => !ids.contains(id));
    } finally {
      // keep partial progress if the network drops mid-way
      if (stale.isNotEmpty) await _save();
    }

    return withParams.where((p) {
      final e = _entries[p.id];
      return e != null && e.params.any((v) => v.toLowerCase().contains(q));
    }).toList();
  }
}

class _Entry {
  final String lastModified;
  final List<String> params;
  _Entry(this.lastModified, this.params);
}
