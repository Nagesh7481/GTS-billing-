import 'dart:convert';

import 'store.dart';
import 'sync.dart';
import 'util.dart';

/// The shared login list (owner + staff + profile info), kept in the phone's store and in Drive's users.enc.
class UsersIndex {
  static Future<Map<String, dynamic>> load() async {
    final m = await Store.I.getJson('users_index');
    m.putIfAbsent('admin', () => {'UserID': 'GTS-572216', 'Password': 'KA06'});
    m['users'] = ((m['users'] ?? []) as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    m['profile'] = Map<String, dynamic>.from((m['profile'] ?? {}) as Map);
    return m;
  }

  /// Saves locally with a fresh timestamp and publishes to Drive (the PC picks it up on its next sync).
  /// Returns an error text when the Drive upload failed (the change is still kept on the phone).
  static Future<String?> save(Map<String, dynamic> index) async {
    index['updated'] = utcNow();
    await Store.I.set('users_index', jsonEncode(index));
    try {
      await SyncService.pushUsers();
      return null;
    } catch (e) {
      return 'Saved on this phone, but could not reach Google Drive yet ($e). It will upload on the next sync.';
    }
  }
}
