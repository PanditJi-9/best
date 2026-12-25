import 'dart:convert';

import 'package:http/http.dart' as http;

import 'sync_cipher.dart';

class WebDavPullResult {
  const WebDavPullResult({required this.plaintextJson, this.etag});
  final String plaintextJson;
  final String? etag;
}

class WebDavPushResult {
  const WebDavPushResult({required this.etag});
  final String? etag;
}

/// Restored & adapted WebDAV client with strict HTTPS enforcement (except loopback)
/// and HTTP conditional writes (`If-Match` / `If-None-Match` -> 412 conflict safety).
class WebDavSync {
  WebDavSync({
    required this.baseUrl,
    required this.username,
    required this.password,
    required http.Client client,
    this.fileName = 'best-sync.bestbak',
    this.timeout = const Duration(seconds: 30),
  }) : _client = client;

  final Uri baseUrl;
  final String username;
  final String password;
  final String fileName;
  final Duration timeout;
  final http.Client _client;

  static WebDavSync? fromSettings({
    required String url,
    required String username,
    required String password,
    required http.Client client,
    String fileName = 'best-sync.bestbak',
  }) {
    final Uri? parsed = Uri.tryParse(url.trim());
    if (parsed == null || !parsed.hasAuthority) return null;
    final bool isLoopback =
        parsed.host == 'localhost' || parsed.host == '127.0.0.1';
    if (parsed.scheme != 'https' && !(parsed.scheme == 'http' && isLoopback)) {
      return null;
    }
    return WebDavSync(
      baseUrl: parsed,
      username: username,
      password: password,
      client: client,
      fileName: fileName,
    );
  }

  Uri get _fileUri {
    final String base = baseUrl.toString();
    final String joined = base.endsWith('/')
        ? '$base$fileName'
        : '$base/$fileName';
    return Uri.parse(joined);
  }

  Map<String, String> get _authHeaders {
    final String creds = base64Encode(utf8.encode('$username:$password'));
    return <String, String>{'Authorization': 'Basic $creds'};
  }

  Future<WebDavPushResult> push({
    required String plaintextJson,
    required String passphrase,
    String? ifMatchEtag,
    bool createOnlyIfMissing = false,
  }) async {
    final String sealed = await SyncCipher.seal(
      plaintext: plaintextJson,
      passphrase: passphrase,
    );
    final Map<String, String> headers = <String, String>{
      ..._authHeaders,
      'Content-Type': 'application/json; charset=utf-8',
      if (ifMatchEtag != null && ifMatchEtag.isNotEmpty)
        'If-Match': ifMatchEtag
      else if (createOnlyIfMissing)
        'If-None-Match': '*',
    };

    final http.Response res = await _client
        .put(_fileUri, headers: headers, body: sealed)
        .timeout(timeout);
    if (res.statusCode == 412) {
      throw const SyncCipherException(
        'HTTP 412 Conflict: Remote backup changed. Pull first to avoid overwriting.',
      );
    }
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw SyncCipherException(
        'WebDAV authentication failed (HTTP ${res.statusCode}).',
      );
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw SyncCipherException(
        'WebDAV upload failed (HTTP ${res.statusCode}).',
      );
    }
    return WebDavPushResult(etag: res.headers['etag']);
  }

  Future<WebDavPullResult?> pull({required String passphrase}) async {
    final http.Response res = await _client
        .get(_fileUri, headers: _authHeaders)
        .timeout(timeout);
    if (res.statusCode == 404) return null;
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw SyncCipherException(
        'WebDAV authentication failed (HTTP ${res.statusCode}).',
      );
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw SyncCipherException(
        'WebDAV download failed (HTTP ${res.statusCode}).',
      );
    }
    final String plaintext = await SyncCipher.open(
      envelopeJson: res.body,
      passphrase: passphrase,
    );
    return WebDavPullResult(
      plaintextJson: plaintext,
      etag: res.headers['etag'],
    );
  }
}
