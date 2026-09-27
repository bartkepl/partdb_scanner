import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import '../l10n/app_localizations.dart';
import '../services/api_service.dart';
import '../services/oauth_service.dart';
import 'barcode_scan_page.dart';

class ConfigPage extends StatefulWidget {
  final ApiService apiService;
  const ConfigPage({required this.apiService, super.key});

  @override
  State<ConfigPage> createState() => _ConfigPageState();
}

class _ConfigPageState extends State<ConfigPage> {
  final TextEditingController _urlController = TextEditingController();
  final TextEditingController _tokenController = TextEditingController();

  double _selectedZoom = 2.0;

  final List<double> _zoomLevels = [
    1.0, 1.25, 1.5, 1.75,
    2.0, 2.25, 2.5, 2.75,
    3.0,
  ];

  bool _loading = false;
  bool _tokenHidden = false;
  String _status = '';
  String _appVersion = '';
  bool _sunmiEnabled = true;
  bool _niimbotEnabled = true;
  String _selectedLocale = 'en';
  String _authMethod = 'token';
  bool _oauthLoading = false;
  String _oauthStatus = '';
  final _oauthService = OAuthService();

  @override
  void initState() {
    super.initState();
    _loadAppVersion();
    _urlController.text = widget.apiService.baseUrl;
    // In OAuth mode `token` is a short-lived OAuth access token — never
    // offer it as the API token (saving it would break after an hour).
    final hasApiToken = widget.apiService.authMethod == 'token' && widget.apiService.token.isNotEmpty;
    _tokenController.text = hasApiToken ? widget.apiService.token : '';
    _tokenHidden = hasApiToken;
    _selectedZoom = widget.apiService.zoomLevel;
    _sunmiEnabled = widget.apiService.sunmiEnabled;
    _niimbotEnabled = widget.apiService.niimbotEnabled;
    _selectedLocale = widget.apiService.locale;
    _authMethod = widget.apiService.authMethod;
  }

  Future<void> _loadAppVersion() async {
    final info = await PackageInfo.fromPlatform();
    setState(() {
      _appVersion = '${info.version}+${info.buildNumber}';
    });
  }

  Future<void> _scanToken() async {
    final scanned = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => BarcodeScanPage(apiService: widget.apiService),
      ),
    );
    if (scanned != null && scanned.isNotEmpty) {
      setState(() {
        _tokenController.text = scanned;
        _tokenHidden = false;
      });
    }
  }

  Future<void> _save() async {
    final l10n = AppLocalizations.of(context)!;
    setState(() {
      _loading = true;
      _status = '';
    });

    final tokenToSave =
    _tokenHidden ? widget.apiService.token : _tokenController.text.trim();

    await widget.apiService
        .saveConfig(_urlController.text.trim(), tokenToSave);

    try {
      final info = await widget.apiService.getCurrentTokenInfo();
      setState(() {
        _status = l10n.configTokenOk(info['user']?.toString() ?? 'unknown');
        _tokenHidden = true;
      });
    } catch (e) {
      setState(() {
        _status = l10n.configTokenSavedButFailed(e.toString());
      });
    } finally {
      setState(() {
        _loading = false;
      });
    }
  }

  Future<void> _loginWithOAuth() async {
    final l10n = AppLocalizations.of(context)!;
    final url = _urlController.text.trim();
    if (url.isEmpty) {
      setState(() => _oauthStatus = l10n.configOAuthNeedsUrl);
      return;
    }

    setState(() {
      _oauthLoading = true;
      _oauthStatus = '';
    });

    try {
      await widget.apiService.saveServerUrl(url);

      // Reuse the cached client only if it was registered for the scopes
      // the app requests now - otherwise the server rejects the login.
      final api = widget.apiService;
      final cachedUsable = api.oauthClientId.isNotEmpty && api.oauthClientScope == OAuthService.scope;
      String? clientId = cachedUsable ? api.oauthClientId : await _oauthService.registerClient(url);

      if (clientId == null || clientId.isEmpty) {
        if (!mounted) return;
        clientId = await _promptForClientId();
        if (clientId == null || clientId.isEmpty) {
          setState(() => _oauthLoading = false);
          return;
        }
      }

      final result = await _oauthService.authorizeAndExchange(url, clientId);
      await widget.apiService.saveOAuthSession(
        accessToken: result.accessToken,
        refreshToken: result.refreshToken,
        expiry: result.expiresAt,
        clientId: clientId,
        clientScope: OAuthService.scope,
      );

      try {
        await widget.apiService.verifyAccess();
        if (!mounted) return;
        final claims = widget.apiService.oauthTokenClaims;
        final user = claims['sub']?.toString() ?? '?';
        final scopes = (claims['scopes'] is List)
            ? (claims['scopes'] as List).map((s) => s.toString()).toList()
            : <String>[];
        setState(() {
          _oauthStatus = l10n.configOAuthLoggedInAs(
              scopes.isEmpty ? user : '$user, ${scopes.join(' ')}');
          // The consent screen lets the user pick a lower access level.
          if (scopes.isNotEmpty && !scopes.contains('edit')) {
            _oauthStatus += '\n${l10n.configOAuthReadOnly}';
          }
        });
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _oauthStatus = l10n.configOAuthLoggedInButFailed(e.toString());
        });
      }
    } on OAuthCancelledException {
      if (mounted) setState(() => _oauthStatus = l10n.configOAuthCancelled);
    } catch (e) {
      if (mounted) setState(() => _oauthStatus = l10n.configOAuthFailed(e.toString()));
    } finally {
      if (mounted) setState(() => _oauthLoading = false);
    }
  }

  Future<void> _logoutOAuth() async {
    await widget.apiService.clearAuth();
    if (mounted) setState(() => _oauthStatus = '');
  }

  Future<String?> _promptForClientId() async {
    final l10n = AppLocalizations.of(context)!;
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.configOAuthClientIdTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.configOAuthClientIdExplanation),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: SelectableText(
                    OAuthService.redirectUri,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.copy, size: 18),
                  tooltip: l10n.configOAuthRedirectUriLabel,
                  onPressed: () {
                    Clipboard.setData(const ClipboardData(text: OAuthService.redirectUri));
                    ScaffoldMessenger.of(dialogContext).showSnackBar(
                      SnackBar(content: Text(l10n.configOAuthRedirectUriCopied)),
                    );
                  },
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              decoration: InputDecoration(labelText: l10n.configOAuthClientIdLabel),
              autofocus: true,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(l10n.cancel),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text.trim()),
            child: Text(l10n.configOAuthClientIdContinue),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.configTitle)),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(12.0),
        child: Column(
          children: [
            TextField(
              controller: _urlController,
              decoration: InputDecoration(
                labelText: l10n.configBaseUrlHint,
              ),
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                l10n.configAuthMethod,
                style: const TextStyle(fontSize: 16),
              ),
            ),
            const SizedBox(height: 4),
            SegmentedButton<String>(
              segments: [
                ButtonSegment(value: 'token', label: Text(l10n.configAuthMethodToken)),
                ButtonSegment(value: 'oauth', label: Text(l10n.configAuthMethodOAuth)),
              ],
              selected: {_authMethod},
              onSelectionChanged: (selection) {
                setState(() {
                  _authMethod = selection.first;
                  _status = '';
                  _oauthStatus = '';
                });
              },
            ),
            const SizedBox(height: 12),
            if (_authMethod == 'token') ...[
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _tokenController,
                      obscureText: _tokenHidden,
                      decoration: InputDecoration(
                        labelText: 'API Token',
                        suffixIcon: IconButton(
                          icon: Icon(_tokenHidden ? Icons.visibility : Icons.visibility_off),
                          onPressed: () => setState(() {
                            _tokenHidden = !_tokenHidden;
                          }),
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.qr_code_scanner),
                    tooltip: l10n.configScanToken,
                    onPressed: _scanToken,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              ElevatedButton(
                onPressed: _loading ? null : _save,
                child: _loading
                    ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
                    : Text(l10n.configSaveAndVerify),
              ),
              const SizedBox(height: 12),
              Text(_status),
            ] else ...[
              Text(
                l10n.configOAuthExplanation,
                style: TextStyle(fontSize: 13, color: Colors.grey[500]),
              ),
              const SizedBox(height: 12),
              if (widget.apiService.authMethod == 'oauth' && widget.apiService.token.isNotEmpty)
                ElevatedButton.icon(
                  onPressed: _oauthLoading ? null : _logoutOAuth,
                  icon: const Icon(Icons.logout),
                  label: Text(l10n.configOAuthLogout),
                )
              else
                ElevatedButton(
                  onPressed: _oauthLoading ? null : _loginWithOAuth,
                  child: _oauthLoading
                      ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                      : Text(l10n.configOAuthLogin),
                ),
              const SizedBox(height: 12),
              Text(_oauthStatus),
            ],
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  l10n.configZoomLevel,
                  style: const TextStyle(fontSize: 16),
                ),
                SizedBox(
                  width: 110,
                  child: DropdownButton<double>(
                    isExpanded: true,
                    value: _selectedZoom,
                    items: _zoomLevels.map((z) {
                      return DropdownMenuItem<double>(
                        value: z,
                        child: Text('x${z.toString().replaceAll('.', ',')}'),
                      );
                    }).toList(),
                    onChanged: (value) {
                      if (value != null) {
                        setState(() {
                          _selectedZoom = value;
                          widget.apiService.saveZoomLevel(_selectedZoom);
                        });
                      }
                    },
                  ),
                ),
              ],
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  l10n.configLanguage,
                  style: const TextStyle(fontSize: 16),
                ),
                DropdownButton<String>(
                  value: _selectedLocale,
                  items: const [
                    DropdownMenuItem(value: 'en', child: Text('English')),
                    DropdownMenuItem(value: 'pl', child: Text('Polski')),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      setState(() => _selectedLocale = value);
                      widget.apiService.saveLocale(value);
                    }
                  },
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Divider(),
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(
                  l10n.configPrinters,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ),
            ),
            SwitchListTile(
              title: Text(l10n.configSunmiTitle),
              subtitle: Text(l10n.configSunmiSubtitle),
              value: _sunmiEnabled,
              onChanged: (value) {
                setState(() => _sunmiEnabled = value);
                widget.apiService.saveSunmiEnabled(value);
              },
              contentPadding: EdgeInsets.zero,
            ),
            SwitchListTile(
              title: Text(l10n.configNiimbotTitle),
              subtitle: Text(l10n.configNiimbotSubtitle),
              value: _niimbotEnabled,
              onChanged: (value) {
                setState(() => _niimbotEnabled = value);
                widget.apiService.saveNiimbotEnabled(value);
              },
              contentPadding: EdgeInsets.zero,
            ),
            const SizedBox(height: 24),
            if (_appVersion.isNotEmpty)
              Text(
                l10n.configAppVersion(_appVersion),
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.grey[600],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
