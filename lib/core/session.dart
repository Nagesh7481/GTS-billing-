import 'dart:convert';

import 'store.dart';

/// Who is signed in, and what they may do - same rules as the desktop app.
/// The owner ("super user") sees every bill; a normal user only sees the bills they created.
class AppUser {
  final String id, name, level; // level: full | custom
  final Map<String, String> access;
  const AppUser(this.id, this.name, this.level, this.access);
}

class Session {
  static AppUser? current; // null while signed in as the owner / super user

  static bool get isAdmin => current == null;
  static String get creatorId => current?.id ?? '';
  static String get displayName => current == null ? 'Super user' : (current!.name.isEmpty ? current!.id : current!.name);

  static const features = [
    ['invoice', 'Invoices'], ['quotation', 'Quotations'], ['draft', 'Drafts'], ['purchase', 'Purchase Bills'],
    ['eway', 'E-way Bill'], ['documents', 'Documents'], ['settings', 'Settings'],
  ];

  /// Every permission the desktop app knows (the phone only uses some of them).
  static const allFeatures = [
    ['invoice', 'Invoices'], ['quotation', 'Quotations'], ['draft', 'Drafts'], ['purchase', 'Purchase Bills'],
    ['eway', 'E-way Bill'], ['documents', 'Documents'], ['customise', 'Customise Format'],
    ['developer', 'Developer Options'], ['settings', 'Settings'], ['users', 'Manage Users'],
  ];

  static bool can(String feature, [String need = 'read']) {
    final u = current;
    if (u == null || u.level == 'full') return true;
    const order = {'none': 0, 'read': 1, 'write': 2};
    return (order[u.access[feature] ?? 'none'] ?? 0) >= (order[need] ?? 1);
  }

  static const _defaultAdmin = {'UserID': 'GTS-572216', 'Password': 'KA06'};

  /// Returns an error text, or null when the login worked.
  static Future<String?> login(String uid, String pw) async {
    final idx = await Store.I.getJson('users_index');
    final admin = Map<String, dynamic>.from((idx['admin'] as Map?) ?? _defaultAdmin);
    if (uid == admin['UserID'] && pw == admin['Password']) {
      current = null;
      return null;
    }
    for (final u in (idx['users'] as List? ?? [])) {
      if (u['UserID'] == uid && u['Password'] == pw) {
        Map<String, String> acc = {};
        try {
          final raw = jsonDecode((u['AccessJSON'] ?? '{}').toString()) as Map;
          acc = raw.map((k, v) => MapEntry('$k', '$v'));
        } catch (_) {}
        current = AppUser(uid, (u['Name'] ?? '').toString(), (u['AccessLevel'] ?? 'custom').toString(), acc);
        return null;
      }
    }
    return 'Wrong user ID or password. (Staff logins arrive after the first sync with the PC.)';
  }

  static void logout() => current = null;
}
