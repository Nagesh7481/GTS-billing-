import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:path/path.dart' as p;

import 'drive_api.dart';
import 'store.dart';
import 'util.dart';

const String kDataFolder = '_data';
const String kAttFolder = 'attachments';

class SyncResult {
  final int pushed, pulled, files;
  final bool usersUpdated;
  SyncResult(this.pushed, this.pulled, this.files, this.usersUpdated);
  @override
  String toString() => 'Sent $pushed, received $pulled' + (files > 0 ? ', $files file(s)' : '');
}

/// Same two-way merge as the desktop app: records live as small JSON files in GTS/_data on Drive, the newest
/// `updated` stamp wins, and deletions travel as markers. Nothing is ever deleted from Drive by a sync.
class SyncService {
  static bool running = false;

  static String _name(String kind, String id) => '${kind}__${pyQuote(id)}.json';

  static List<String>? _parse(String name) {
    if (!name.endsWith('.json') || !name.contains('__')) return null;
    final base = name.substring(0, name.length - 5);
    final i = base.indexOf('__');
    final kind = base.substring(0, i);
    if (!['invoice', 'quotation', 'draft', 'purchase'].contains(kind)) return null;
    return [kind, pyUnquote(base.substring(i + 2))];
  }

  static Future<SyncResult> run() async {
    if (running) throw DriveException('A sync is already running.');
    running = true;
    try {
      final api = DriveApi.I;
      final folder = await api.ensurePath([DriveApi.rootName, kDataFolder]);
      final remoteList = await api.listChildren(folder);
      final remote = {for (final f in remoteList) '${f['name']}': f};
      final local = await Store.I.localItems();

      var pushed = 0;
      for (final it in local) {
        final name = _name(it['kind'] as String, it['id'] as String);
        final r = remote[name];
        final rUpdated = ((r?['appProperties'] as Map?)?['updated'] ?? kEpoch).toString();
        if (r == null || (it['updated'] as String).compareTo(rUpdated) > 0) {
          final body = jsonEncode({
            'kind': it['kind'],
            'id': it['id'],
            'updated': it['updated'],
            'deleted': it['deleted'],
            'data': it['data'],
          });
          await api.uploadBytes(name, folder, Uint8List.fromList(utf8.encode(body)), 'application/json',
              appProperties: {'updated': it['updated'] as String}, existingId: r == null ? null : '${r['id']}');
          pushed++;
        }
      }

      final mine = {for (final i in local) '${i['kind']}|${i['id']}': i['updated'] as String};
      final incoming = <Map<String, dynamic>>[];
      for (final e in remote.entries) {
        final key = _parse(e.key);
        if (key == null) continue;
        final rUpdated = ((e.value['appProperties'] as Map?)?['updated'] ?? kEpoch).toString();
        final have = mine['${key[0]}|${key[1]}'];
        if (have == null || rUpdated.compareTo(have) > 0) {
          try {
            final body = jsonDecode(utf8.decode(await api.download('${e.value['id']}'))) as Map;
            incoming.add({
              'kind': key[0],
              'id': key[1],
              'updated': (body['updated'] ?? rUpdated).toString(),
              'deleted': body['deleted'] == true,
              'data': body['data'] == null ? null : Map<String, dynamic>.from(body['data'] as Map),
            });
          } catch (_) {} // an unreadable file is skipped, never fatal
        }
      }
      final pulled = await Store.I.applyRemote(incoming);
      final files = await _syncAttachments();
      var users = false;
      try {
        users = await pullUsers();
      } catch (_) {}
      await Store.I.set('last_sync', utcNow());
      return SyncResult(pushed, pulled, files, users);
    } finally {
      running = false;
    }
  }

  /// Purchase-bill photos / PDFs follow their records in GTS/_data/attachments.
  static Future<int> _syncAttachments() async {
    final wanted = <String>[];
    for (final r in await Store.I.list('purchase')) {
      for (final f in (r['files'] as List? ?? [])) {
        if ('$f'.isNotEmpty) wanted.add('$f');
      }
    }
    if (wanted.isEmpty) return 0;
    final api = DriveApi.I;
    final folder = await api.ensurePath([DriveApi.rootName, kDataFolder, kAttFolder]);
    final remote = {for (final f in await api.listChildren(folder, fields: 'id,name')) '${f['name']}': '${f['id']}'};
    await Directory(Store.I.filesDir).create(recursive: true);
    var moved = 0;
    for (final name in wanted) {
      final path = p.join(Store.I.filesDir, name);
      final exists = File(path).existsSync();
      if (exists && !remote.containsKey(name)) {
        await api.uploadBytes(name, folder, await File(path).readAsBytes(), 'application/octet-stream');
        moved++;
      } else if (!exists && remote.containsKey(name)) {
        await File(path).writeAsBytes(await api.download(remote[name]!));
        moved++;
      }
    }
    return moved;
  }

  // ------------------------------------------------------------------ logins shared with the PC (two-way)
  /// GTS/Users/users.enc  =  salt(16) | nonce(12) | AES-256-GCM ciphertext + tag(16),
  /// key = PBKDF2-HMAC-SHA256('kEy', salt, 20000).  Payload: {admin, users, profile, updated}.
  /// Whichever side changed last wins. Returns true when this phone's copy changed.
  static Future<bool> pullUsers() async {
    final api = DriveApi.I;
    final root = await api.find(DriveApi.rootName, 'root', folder: true);
    if (root == null) return false;
    final folder = await api.find('Users', root, folder: true);
    final id = folder == null ? null : await api.find('users.enc', folder);
    final local = await Store.I.getJson('users_index');
    final localUpd = '${local['updated'] ?? ''}';
    if (id != null) {
      final remote = await _decryptUsers(await api.download(id));
      if (remote != null) {
        final ru = '${remote['updated'] ?? ''}';
        if (local.isEmpty || ru.compareTo(localUpd) > 0) {
          await Store.I.set('users_index', jsonEncode(remote));
          return true;
        }
        if (localUpd.compareTo(ru) > 0) await pushUsers();
      }
    } else if (localUpd.isNotEmpty) {
      await pushUsers();
    }
    return false;
  }

  static Future<Map<String, dynamic>?> _decryptUsers(Uint8List blob) async {
    try {
      if (blob.length < 45) return null;
      final kdf = Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: 20000, bits: 256);
      final key = await kdf.deriveKeyFromPassword(password: 'kEy', nonce: blob.sublist(0, 16));
      final box = SecretBox.fromConcatenation(blob.sublist(16), nonceLength: 12, macLength: 16);
      final plain = await AesGcm.with256bits().decrypt(box, secretKey: key);
      return Map<String, dynamic>.from(jsonDecode(utf8.decode(plain)) as Map);
    } catch (_) {
      return null;
    }
  }

  /// Publishes this phone's login list (after the owner changed users or profile here).
  static Future<void> pushUsers() async {
    final api = DriveApi.I;
    final text = await Store.I.get('users_index');
    if (text.isEmpty) return;
    final rnd = Random.secure();
    final salt = Uint8List.fromList(List<int>.generate(16, (_) => rnd.nextInt(256)));
    final kdf = Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: 20000, bits: 256);
    final key = await kdf.deriveKeyFromPassword(password: 'kEy', nonce: salt);
    final box = await AesGcm.with256bits().encrypt(utf8.encode(text), secretKey: key);
    final blob = Uint8List.fromList([...salt, ...box.concatenation()]);
    final folder = await api.ensurePath([DriveApi.rootName, 'Users']);
    await api.putFile('users.enc', folder, blob, 'application/octet-stream');
  }

  // ------------------------------------------------------------------ PDFs into the dated folder structure
  /// GTS/<year>/<MM - Month>/<dd-MM-yyyy>/<Invoices|Quotations|Drafts>/pdf/<ID>_<customer>.pdf
  static Future<void> uploadBillPdf(Map<String, dynamic> rec, Uint8List pdf) async {
    final api = DriveApi.I;
    final kind = rec['status'] == 'draft' ? 'draft' : '${rec['doc_type']}';
    final folderName = {'invoice': 'Invoices', 'quotation': 'Quotations', 'draft': 'Drafts'}[kind] ?? 'Invoices';
    var day = DateTime.tryParse('${rec['created'] ?? ''}') ?? DateTime.now();
    final path = [
      DriveApi.rootName,
      '${day.year}',
      '${two(day.month)} - ${kMonths[day.month - 1]}',
      '${two(day.day)}-${two(day.month)}-${day.year}',
      folderName,
      'pdf',
    ];
    final folder = await api.ensurePath(path);
    await api.putFile('${safeName('${rec['id']}')}_${safeName('${rec['customer']}')}.pdf', folder, pdf, 'application/pdf');
  }

  /// GTS/<year>/<MM - Month>/<dd-MM-yyyy>/Purchase Bills/<ID>_<name>/<file>
  static Future<void> uploadPurchaseFiles(Map<String, dynamic> rec) async {
    final api = DriveApi.I;
    final day = DateTime.now();
    final base = [
      DriveApi.rootName,
      '${day.year}',
      '${two(day.month)} - ${kMonths[day.month - 1]}',
      '${two(day.day)}-${two(day.month)}-${day.year}',
      'Purchase Bills',
      '${rec['id']}_${safeName('${rec['name']}')}',
    ];
    final folder = await api.ensurePath(base);
    for (final f in (rec['files'] as List? ?? [])) {
      final path = p.join(Store.I.filesDir, '$f');
      if (!File(path).existsSync()) continue;
      final mime = '$f'.toLowerCase().endsWith('.pdf') ? 'application/pdf' : 'application/octet-stream';
      await api.putFile('$f', folder, await File(path).readAsBytes(), mime);
    }
  }
}
