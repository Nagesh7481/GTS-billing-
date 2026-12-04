import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import 'store.dart';

class DriveException implements Exception {
  final String message;
  DriveException(this.message);
  @override
  String toString() => message;
}

const String kFolderMime = 'application/vnd.google-apps.folder';

/// Google Drive (REST) with the store's built-in OAuth client. The phone connects to the same Google account
/// as the Windows app: either through the sign-in approval bundled in assets/google_token.json (fully automatic),
/// or - if that file wasn't added when the app was built - with a single one-time Google sign-in.
class DriveApi {
  DriveApi._();
  static final DriveApi I = DriveApi._();

  static const String scope = 'https://www.googleapis.com/auth/drive.file';
  static const String rootName = 'GTS';

  String? _access;
  DateTime _expires = DateTime.fromMillisecondsSinceEpoch(0);
  Map<String, String>? _client;

  Future<Map<String, String>> client() async {
    if (_client != null) return _client!;
    try {
      final j = jsonDecode(await rootBundle.loadString('assets/google_client.json')) as Map;
      final c = (j['installed'] ?? j['web'] ?? {}) as Map;
      _client = {'id': '${c['client_id'] ?? ''}', 'secret': '${c['client_secret'] ?? ''}'};
    } catch (_) {
      _client = {'id': '', 'secret': ''};
    }
    return _client!;
  }

  /// First start after install: pick up the bundled sign-in approval (once per distinct token).
  Future<void> seedFromBundle() async {
    try {
      final text = await rootBundle.loadString('assets/google_token.json');
      final j = jsonDecode(text) as Map;
      final rt = '${j['refresh_token'] ?? ''}';
      if (rt.isEmpty) return;
      final s = Store.I;
      if ((await s.get('drive_refresh')).isNotEmpty || (await s.get('drive_seeded')) == rt) return;
      await s.set('drive_refresh', rt);
      await s.set('drive_seeded', rt);
      if ('${j['account_email'] ?? ''}'.isNotEmpty) await s.set('drive_email', '${j['account_email']}');
    } catch (_) {}
  }

  Future<bool> isConnected() async => (await Store.I.get('drive_refresh')).isNotEmpty;
  Future<String> email() => Store.I.get('drive_email');

  Future<void> disconnect() async {
    await Store.I.set('drive_refresh', '');
    await Store.I.set('drive_email', '');
    _access = null;
  }

  Future<String> _token() async {
    if (_access != null && DateTime.now().isBefore(_expires.subtract(const Duration(seconds: 60)))) return _access!;
    final rt = await Store.I.get('drive_refresh');
    if (rt.isEmpty) throw DriveException('Google Drive is not connected.');
    final c = await client();
    final r = await http.post(Uri.parse('https://oauth2.googleapis.com/token'), body: {
      'client_id': c['id']!,
      'client_secret': c['secret']!,
      'refresh_token': rt,
      'grant_type': 'refresh_token',
    });
    final j = jsonDecode(r.body) as Map;
    if (r.statusCode != 200) {
      if ('${j['error']}' == 'invalid_grant') {
        await disconnect();
        throw DriveException('Google sign-in expired or was revoked - please connect again.');
      }
      throw DriveException('Google sign-in failed: ${j['error_description'] ?? j['error'] ?? r.statusCode}');
    }
    _access = '${j['access_token']}';
    _expires = DateTime.now().add(Duration(seconds: (j['expires_in'] as num?)?.toInt() ?? 3000));
    return _access!;
  }

  /// Step 1 of the one-time Google sign-in: starts a tiny listener on the phone and returns the page to open.
  Future<AuthSession> beginAuth() async {
    final c = await client();
    if (c['id']!.isEmpty) throw DriveException('The app has no Google client file (assets/google_client.json).');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final redirect = 'http://127.0.0.1:${server.port}';
    final url = Uri.https('accounts.google.com', '/o/oauth2/v2/auth', {
      'client_id': c['id']!,
      'redirect_uri': redirect,
      'response_type': 'code',
      'scope': scope,
      'access_type': 'offline',
      'prompt': 'consent',
    });
    final s = AuthSession(url, redirect, server);
    server.listen((req) async {
      final code = req.uri.queryParameters['code'];
      final err = req.uri.queryParameters['error'];
      req.response.headers.contentType = ContentType.html;
      if (code == null && err == null) {
        req.response.statusCode = 404;
        await req.response.close();
        return;
      }
      req.response.write('<html><body style="font-family:sans-serif;text-align:center;margin-top:60px">'
          '<h2>${code != null ? 'Google Drive connected' : 'Not connected'}</h2>'
          '<p>You can close this tab and go back to GTS Billing.</p></body></html>');
      await req.response.close();
      if (!s._done.isCompleted) s._done.complete(code ?? '');
    });
    return s;
  }

  /// Step 2: swaps the approval code for a long-lived sign-in and stores it. Returns the account's email.
  Future<String> finishAuth(AuthSession s, String code) async {
    final c = await client();
    final r = await http.post(Uri.parse('https://oauth2.googleapis.com/token'), body: {
      'code': code,
      'client_id': c['id']!,
      'client_secret': c['secret']!,
      'redirect_uri': s.redirect,
      'grant_type': 'authorization_code',
    });
    final j = jsonDecode(r.body) as Map;
    if (r.statusCode != 200 || '${j['refresh_token'] ?? ''}'.isEmpty) {
      throw DriveException('Google did not accept the sign-in (${j['error_description'] ?? j['error'] ?? r.statusCode}). '
          'If it keeps failing, remove "GTS Billing" at myaccount.google.com/permissions and try again.');
    }
    await Store.I.set('drive_refresh', '${j['refresh_token']}');
    _access = '${j['access_token']}';
    _expires = DateTime.now().add(Duration(seconds: (j['expires_in'] as num?)?.toInt() ?? 3000));
    final em = await about();
    return em['email'] as String;
  }

  // ------------------------------------------------------------------ REST helpers
  Future<Map<String, String>> _headers() async => {'Authorization': 'Bearer ${await _token()}'};

  Future<Map<String, dynamic>> _json(http.Response r) async {
    if (r.statusCode >= 200 && r.statusCode < 300) {
      return r.body.isEmpty ? {} : Map<String, dynamic>.from(jsonDecode(r.body) as Map);
    }
    String msg = 'Drive error ${r.statusCode}';
    try {
      msg = '${(jsonDecode(r.body) as Map)['error']['message']}';
    } catch (_) {}
    throw DriveException(msg);
  }

  Future<Map<String, dynamic>> about() async {
    final r = await http.get(
        Uri.https('www.googleapis.com', '/drive/v3/about', {'fields': 'user(emailAddress),storageQuota'}),
        headers: await _headers());
    final j = await _json(r);
    final em = '${(j['user'] ?? {})['emailAddress'] ?? ''}';
    if (em.isNotEmpty) await Store.I.set('drive_email', em);
    final q = (j['storageQuota'] ?? {}) as Map;
    return {
      'email': em,
      'used': int.tryParse('${q['usage'] ?? 0}') ?? 0,
      'limit': q['limit'] == null ? null : int.tryParse('${q['limit']}'),
    };
  }

  String _esc(String s) => s.replaceAll('\\', '\\\\').replaceAll("'", "\\'");

  Future<List<Map<String, dynamic>>> listChildren(String parent,
      {String fields = 'id,name,mimeType,appProperties,size,modifiedTime'}) async {
    final out = <Map<String, dynamic>>[];
    String? page;
    do {
      final r = await http.get(
          Uri.https('www.googleapis.com', '/drive/v3/files', {
            'q': "'$parent' in parents and trashed=false",
            'fields': 'nextPageToken,files($fields)',
            'pageSize': '1000',
            'spaces': 'drive',
            if (page != null) 'pageToken': page,
          }),
          headers: await _headers());
      final j = await _json(r);
      out.addAll(((j['files'] ?? []) as List).map((e) => Map<String, dynamic>.from(e as Map)));
      page = j['nextPageToken'] as String?;
    } while (page != null);
    return out;
  }

  Future<String?> find(String name, String parent, {bool folder = false}) async {
    var q = "name='${_esc(name)}' and '$parent' in parents and trashed=false";
    if (folder) q += " and mimeType='$kFolderMime'";
    final r = await http.get(
        Uri.https('www.googleapis.com', '/drive/v3/files', {'q': q, 'fields': 'files(id,name)', 'pageSize': '1', 'spaces': 'drive'}),
        headers: await _headers());
    final j = await _json(r);
    final f = (j['files'] ?? []) as List;
    return f.isEmpty ? null : '${f.first['id']}';
  }

  Future<String> ensurePath(List<String> parts, [Map<String, String>? cache]) async {
    var parent = 'root';
    cache ??= {};
    for (var i = 0; i < parts.length; i++) {
      final key = parts.sublist(0, i + 1).join('/');
      if (cache.containsKey(key)) {
        parent = cache[key]!;
        continue;
      }
      var id = await find(parts[i], parent, folder: true);
      if (id == null) {
        final r = await http.post(Uri.https('www.googleapis.com', '/drive/v3/files', {'fields': 'id'}),
            headers: {...await _headers(), 'Content-Type': 'application/json'},
            body: jsonEncode({'name': parts[i], 'mimeType': kFolderMime, 'parents': [parent]}));
        id = '${(await _json(r))['id']}';
      }
      cache[key] = id;
      parent = id;
    }
    return parent;
  }

  /// Creates a file (or replaces the content of [existingId]).
  Future<String> uploadBytes(String name, String parent, Uint8List bytes, String mime,
      {Map<String, String>? appProperties, String? existingId}) async {
    final boundary = 'gts${DateTime.now().microsecondsSinceEpoch}';
    final meta = <String, dynamic>{
      if (existingId == null) 'name': name,
      if (existingId == null) 'parents': [parent],
      if (appProperties != null) 'appProperties': appProperties,
    };
    final b = BytesBuilder();
    b.add(utf8.encode('--$boundary\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n${jsonEncode(meta)}\r\n'));
    b.add(utf8.encode('--$boundary\r\nContent-Type: $mime\r\n\r\n'));
    b.add(bytes);
    b.add(utf8.encode('\r\n--$boundary--'));
    final headers = {...await _headers(), 'Content-Type': 'multipart/related; boundary=$boundary'};
    final http.Response r;
    if (existingId == null) {
      r = await http.post(Uri.https('www.googleapis.com', '/upload/drive/v3/files', {'uploadType': 'multipart', 'fields': 'id'}),
          headers: headers, body: b.toBytes());
    } else {
      r = await http.patch(
          Uri.https('www.googleapis.com', '/upload/drive/v3/files/$existingId', {'uploadType': 'multipart', 'fields': 'id'}),
          headers: headers, body: b.toBytes());
    }
    return '${(await _json(r))['id']}';
  }

  /// Upload by name: replaces a same-named file in [parent], otherwise creates it.
  Future<String> putFile(String name, String parent, Uint8List bytes, String mime, {Map<String, String>? appProperties}) async {
    final existing = await find(name, parent);
    return uploadBytes(name, parent, bytes, mime, appProperties: appProperties, existingId: existing);
  }

  Future<Uint8List> download(String fileId) async {
    final r = await http.get(Uri.https('www.googleapis.com', '/drive/v3/files/$fileId', {'alt': 'media'}),
        headers: await _headers());
    if (r.statusCode != 200) throw DriveException('Download failed (${r.statusCode}).');
    return r.bodyBytes;
  }

  Future<void> trash(String fileId) async {
    final r = await http.patch(Uri.https('www.googleapis.com', '/drive/v3/files/$fileId'),
        headers: {...await _headers(), 'Content-Type': 'application/json'}, body: jsonEncode({'trashed': true}));
    await _json(r);
  }
}


/// A sign-in in progress (see [DriveApi.beginAuth]).
class AuthSession {
  final Uri url;
  final String redirect;
  final HttpServer server;
  final Completer<String> _done = Completer<String>();
  AuthSession(this.url, this.redirect, this.server);

  /// Completes with the approval code if the browser reached the phone's listener ('' if refused).
  Future<String> get serverCode => _done.future;

  Future<void> close() async {
    try {
      await server.close(force: true);
    } catch (_) {}
  }
}
