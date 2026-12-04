import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import 'session.dart';
import 'util.dart';

/// Local database. Records are kept in the same JSON shape as the desktop app, together with their
/// `updated` stamp, so the two sides can be merged through Google Drive without any conversion.
class Store {
  Store._();
  static final Store I = Store._();

  late Database db;
  late String filesDir;

  Future<void> init() async {
    final dir = await getDatabasesPath();
    db = await openDatabase(
      p.join(dir, 'gts_billing.db'),
      version: 1,
      onCreate: (d, v) async {
        await d.execute('CREATE TABLE records(kind TEXT NOT NULL, id TEXT NOT NULL, updated TEXT NOT NULL, '
            'deleted INTEGER NOT NULL DEFAULT 0, data TEXT NOT NULL DEFAULT \'\', PRIMARY KEY(kind, id))');
        await d.execute('CREATE TABLE kv(k TEXT PRIMARY KEY, v TEXT)');
        await d.execute('CREATE TABLE hsn(code TEXT NOT NULL, descr TEXT NOT NULL, typ TEXT NOT NULL)');
        await d.execute('CREATE INDEX hsn_code ON hsn(code)');
      },
    );
    final docs = await getApplicationDocumentsDirectory();
    filesDir = p.join(docs.path, 'attachments');
  }

  // ------------------------------------------------------------------ key / value
  Future<String> get(String k, [String def = '']) async {
    final r = await db.query('kv', where: 'k = ?', whereArgs: [k]);
    return r.isEmpty ? def : ((r.first['v'] as String?) ?? def);
  }

  Future<void> set(String k, String v) async {
    await db.insert('kv', {'k': k, 'v': v}, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<Map<String, dynamic>> getJson(String k) async {
    final s = await get(k);
    if (s.isEmpty) return {};
    try {
      return Map<String, dynamic>.from(jsonDecode(s) as Map);
    } catch (_) {
      return {};
    }
  }

  Future<void> setJson(String k, Map<String, dynamic> v) => set(k, jsonEncode(v));

  // ------------------------------------------------------------------ records
  /// invoice | quotation | draft | purchase. A normal (non-owner) user only gets the bills they created.
  Future<List<Map<String, dynamic>>> list(String kind, {bool allUsers = false}) async {
    final rows = await db.query('records', where: 'kind = ? AND deleted = 0', whereArgs: [kind]);
    final out = <Map<String, dynamic>>[];
    final me = Session.creatorId;
    for (final r in rows) {
      try {
        final m = Map<String, dynamic>.from(jsonDecode(r['data'] as String) as Map);
        if (!allUsers && kind != 'purchase' && !Session.isAdmin && (m['created_by'] ?? '').toString() != me) {
          continue;
        }
        out.add(m);
      } catch (_) {}
    }
    out.sort((a, b) => (b['created'] ?? '').toString().compareTo((a['created'] ?? '').toString()));
    return out;
  }

  Future<Map<String, int>> counts() async {
    return {
      'invoice': (await list('invoice')).length,
      'quotation': (await list('quotation')).length,
      'draft': (await list('draft')).length,
    };
  }

  Future<Map<String, dynamic>?> find(String kind, String id) async {
    final r = await db.query('records', where: 'kind = ? AND id = ? AND deleted = 0', whereArgs: [kind, id]);
    if (r.isEmpty) return null;
    return Map<String, dynamic>.from(jsonDecode(r.first['data'] as String) as Map);
  }

  Future<bool> billNumberTaken(String docType, String number, String? ownId) async {
    final n = number.trim().toLowerCase();
    final all = await list(docType, allUsers: true);
    return all.any((r) => (r['id'] ?? '').toString().trim().toLowerCase() == n && (r['id'] ?? '').toString() != ownId);
  }

  static String kindOf(Map<String, dynamic> rec) => rec['status'] == 'draft' ? 'draft' : (rec['doc_type'] ?? 'invoice');

  Future<Map<String, dynamic>> save(Map<String, dynamic> rec, {String? kind, bool touch = true}) async {
    final k = kind ?? kindOf(rec);
    if (kind == null && k != 'purchase') {
      if (rec['status'] == 'draft') {
        if (!(rec['id'] ?? '').toString().startsWith('GTDM')) rec['id'] = await _nextId('draft', 'GTDM');
      } else if ((rec['id'] ?? '').toString().trim().isEmpty) {
        throw 'Please enter the bill number.';
      }
      rec.putIfAbsent('created_by', () => Session.creatorId);
    }
    if (touch) rec['updated'] = utcNow();
    await db.insert(
        'records',
        {'kind': k, 'id': rec['id'].toString(), 'updated': rec['updated'] ?? utcNow(), 'deleted': 0, 'data': jsonEncode(rec)},
        conflictAlgorithm: ConflictAlgorithm.replace);
    return rec;
  }

  Future<void> remove(String kind, String id) async {
    await db.insert('records', {'kind': kind, 'id': id, 'updated': utcNow(), 'deleted': 1, 'data': ''},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<String> _nextId(String kind, String prefix) async {
    final rows = await db.query('records', columns: ['id'], where: 'kind = ?', whereArgs: [kind]);
    var top = 0;
    final re = RegExp('^${RegExp.escape(prefix)}(\\d+)\$');
    for (final r in rows) {
      final m = re.firstMatch(r['id'] as String);
      if (m != null) top = top < int.parse(m.group(1)!) ? int.parse(m.group(1)!) : top;
    }
    return '$prefix${(top + 1).toString().padLeft(2, '0')}';
  }

  Future<String> nextPurchaseId() => _nextId('purchase', 'GTPM');

  /// Everything this phone knows, including deletion markers (what sync compares with Drive).
  Future<List<Map<String, dynamic>>> localItems() async {
    final rows = await db.query('records');
    return rows.map((r) {
      Map<String, dynamic>? data;
      if ((r['deleted'] as int) == 0) {
        try {
          data = Map<String, dynamic>.from(jsonDecode(r['data'] as String) as Map);
        } catch (_) {}
      }
      return {
        'kind': r['kind'] as String,
        'id': r['id'] as String,
        'updated': (r['updated'] as String?) ?? kEpoch,
        'deleted': (r['deleted'] as int) == 1,
        'data': data,
      };
    }).toList();
  }

  /// Applies items downloaded from Drive that are newer than the local copy. Returns how many changed.
  Future<int> applyRemote(List<Map<String, dynamic>> items) async {
    var changed = 0;
    final batch = db.batch();
    final local = <String, String>{for (final i in await localItems()) '${i['kind']}|${i['id']}': i['updated'] as String};
    for (final it in items) {
      final key = '${it['kind']}|${it['id']}';
      if ((it['updated'] as String).compareTo(local[key] ?? '') <= 0) continue;
      final deleted = it['deleted'] == true;
      Map<String, dynamic>? data = it['data'] as Map<String, dynamic>?;
      if (!deleted && data == null) continue;
      if (data != null) data['updated'] = it['updated'];
      batch.insert(
          'records',
          {
            'kind': it['kind'],
            'id': it['id'],
            'updated': it['updated'],
            'deleted': deleted ? 1 : 0,
            'data': deleted ? '' : jsonEncode(data),
          },
          conflictAlgorithm: ConflictAlgorithm.replace);
      changed++;
    }
    await batch.commit(noResult: true);
    return changed;
  }

  // ------------------------------------------------------------------ customers (built from saved bills)
  Future<List<Map<String, String>>> searchCustomers(String q) async {
    final n = q.trim().toLowerCase();
    if (n.length < 2) return [];
    final seen = <String>{};
    final out = <Map<String, String>>[];
    for (final kind in ['invoice', 'quotation', 'draft']) {
      for (final r in await list(kind, allUsers: true)) {
        final f = <String, String>{};
        for (final x in (r['fields'] as List? ?? [])) {
          f['${x['key']}'] = '${x['value'] ?? ''}';
        }
        final name = f['r_name'] ?? '';
        if (name.isEmpty || !name.toLowerCase().contains(n) || !seen.add(name.toLowerCase())) continue;
        out.add({for (final k in ['r_name', 'r_address', 'r_city', 'r_state', 'r_state_code', 'r_pin', 'r_gstin', 'r_pan', 'r_phone', 'r_email']) k: f[k] ?? ''});
        if (out.length >= 8) return out;
      }
    }
    return out;
  }

  // ------------------------------------------------------------------ HSN / SAC master
  Future<bool> hsnReady() async => (await get('hsn_loaded')) == '1';

  /// Loads the bundled HSN/SAC list (from the supplied sheet) into the phone's database - once.
  Future<void> seedHsn() async {
    if (await hsnReady()) return;
    final text = await rootBundle.loadString('assets/hsn_master.tsv');
    await db.transaction((txn) async {
      await txn.delete('hsn');
      var batch = txn.batch();
      var n = 0;
      for (final line in const LineSplitter().convert(text)) {
        final c = line.split('\t');
        if (c.length < 3) continue;
        batch.insert('hsn', {'code': c[0], 'descr': c[1], 'typ': c[2]});
        if (++n % 2000 == 0) {
          await batch.commit(noResult: true);
          batch = txn.batch();
        }
      }
      await batch.commit(noResult: true);
    });
    await set('hsn_loaded', '1');
  }

  Future<List<Map<String, String>>> searchHsn(String q, {int limit = 30}) async {
    final t = q.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    if (t.length < 2 || !await hsnReady()) return [];
    List<Map<String, Object?>> rows;
    if (RegExp(r'^\d+$').hasMatch(t)) {
      rows = await db.rawQuery('SELECT code, descr, typ FROM hsn WHERE code LIKE ? ORDER BY length(code), code LIMIT ?', ['$t%', limit]);
    } else {
      final words = t.split(' ');
      final where = words.map((_) => 'lower(descr) LIKE ?').join(' AND ');
      rows = await db.rawQuery(
          'SELECT code, descr, typ FROM hsn WHERE $where ORDER BY (CASE WHEN lower(descr) LIKE ? THEN 0 ELSE 1 END), length(descr) LIMIT ?',
          [...words.map((w) => '%$w%'), '$t%', limit]);
    }
    return rows.map((r) => {'code': '${r['code']}', 'descr': '${r['descr']}', 'typ': '${r['typ']}'}).toList();
  }
}
