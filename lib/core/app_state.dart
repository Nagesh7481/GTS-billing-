import 'package:flutter/material.dart';

import 'drive_api.dart';
import 'store.dart';
import 'sync.dart';

/// App-wide state: theme choice, sync status and a counter that tells list screens to reload.
class AppState {
  AppState._();
  static final AppState I = AppState._();

  final ValueNotifier<Color> accent = ValueNotifier(const Color(0xFF6C5CE7));
  final ValueNotifier<bool> dark = ValueNotifier(false);
  final ValueNotifier<String> syncText = ValueNotifier('');
  final ValueNotifier<bool> syncing = ValueNotifier(false);
  final ValueNotifier<int> dataVersion = ValueNotifier(0);

  Future<void> loadTheme() async {
    final s = await Store.I.getJson('settings');
    final hex = '${s['theme_app'] ?? ''}';
    if (hex.length == 7 && hex.startsWith('#')) {
      accent.value = Color(int.parse('FF${hex.substring(1)}', radix: 16));
    }
    dark.value = s['app_mode'] == 'dark';
  }

  Future<void> saveTheme({Color? color, bool? isDark}) async {
    final s = await Store.I.getJson('settings');
    if (color != null) {
      s['theme_app'] = '#${color.value.toRadixString(16).substring(2).toUpperCase()}';
      accent.value = color;
    }
    if (isDark != null) {
      s['app_mode'] = isDark ? 'dark' : 'light';
      dark.value = isDark;
    }
    await Store.I.setJson('settings', s);
  }

  void changed() => dataVersion.value++;

  /// Two-way sync with the store's Google Drive. Never throws; the result is shown through [syncText].
  Future<String> sync({bool quiet = true}) async {
    if (syncing.value) return syncText.value;
    syncing.value = true;
    syncText.value = 'Syncing...';
    try {
      if (!await DriveApi.I.isConnected()) {
        syncText.value = 'Not connected to Google Drive';
        return syncText.value;
      }
      final r = await SyncService.run();
      final now = DateTime.now();
      syncText.value = 'Synced ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')} - $r';
      if (r.pulled > 0 || r.usersUpdated) changed();
    } catch (e) {
      syncText.value = 'Sync problem: ${e.toString().replaceAll('Exception: ', '')}';
    } finally {
      syncing.value = false;
    }
    return syncText.value;
  }
}
