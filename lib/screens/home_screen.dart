import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/session.dart';
import '../core/store.dart';
import '../theme.dart';
import 'bill_form_screen.dart';
import 'documents_screen.dart';
import 'eway_screen.dart';
import 'login_screen.dart';
import 'profile_screen.dart';
import '../core/drive_api.dart';
import '../core/util.dart';
import '../widgets/connect_drive.dart';
import 'purchase_screen.dart';
import 'records_screen.dart';
import 'settings_screen.dart';
import 'users_screen.dart';

class _Nav {
  final String key, title;
  final IconData icon;
  const _Nav(this.key, this.title, this.icon);
}

const _navs = [
  _Nav('dashboard', 'Dashboard', Icons.dashboard_outlined),
  _Nav('invoice', 'Invoices', Icons.receipt_long_outlined),
  _Nav('quotation', 'Quotations', Icons.request_quote_outlined),
  _Nav('draft', 'Drafts', Icons.edit_note),
  _Nav('purchase', 'Purchase Bills', Icons.shopping_bag_outlined),
  _Nav('eway', 'E-way Bill', Icons.local_shipping_outlined),
  _Nav('documents', 'Documents', Icons.folder_outlined),
  _Nav('users', 'Manage Users', Icons.manage_accounts_outlined),
  _Nav('settings', 'Settings', Icons.settings_outlined),
];

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  String _page = 'dashboard';

  Set<String> _hidden = {};

  bool _show(_Nav n) {
    if (n.key == 'dashboard' || n.key == 'settings') return n.key == 'dashboard' || Session.can('settings');
    if (n.key == 'users') return Session.isAdmin || Session.can('users', 'write');
    return Session.can(n.key) && !_hidden.contains(n.key);
  }

  List<_Nav> get _allowed => _navs.where(_show).toList();

  Future<void> _loadHidden() async {
    final t = await Store.I.get('hidden_nav');
    if (mounted) setState(() => _hidden = t.split(',').where((e) => e.isNotEmpty).toSet());
  }

  @override
  void initState() {
    super.initState();
    _loadHidden();
    AppState.I.sync();
  }

  Widget _body() {
    switch (_page) {
      case 'invoice':
      case 'quotation':
      case 'draft':
        return RecordsScreen(key: ValueKey(_page), kind: _page);
      case 'purchase':
        return const PurchaseScreen();
      case 'eway':
        return const EwayScreen();
      case 'documents':
        return const DocumentsScreen();
      case 'users':
        return const UsersScreen();
      case 'settings':
        return const SettingsScreen();
      default:
        return DashboardPage(onOpen: (k) => setState(() => _page = k));
    }
  }

  Future<void> _create() async {
    final choices = [
      if (Session.can('invoice', 'write')) 'invoice',
      if (Session.can('quotation', 'write')) 'quotation',
    ];
    if (choices.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('You do not have permission to create bills.')));
      return;
    }
    String? type = choices.length == 1 ? choices.first : null;
    type ??= await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Padding(padding: EdgeInsets.all(16), child: Text('What would you like to create?', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16))),
          ListTile(
            leading: const Icon(Icons.receipt_long, color: kInvoiceColor),
            title: const Text('Bill / Invoice'),
            subtitle: const Text('Sales bill with optional GST'),
            onTap: () => Navigator.pop(ctx, 'invoice'),
          ),
          ListTile(
            leading: const Icon(Icons.request_quote, color: kQuotationColor),
            title: const Text('Quotation'),
            subtitle: const Text('Price estimate for a customer'),
            onTap: () => Navigator.pop(ctx, 'quotation'),
          ),
        ]),
      ),
    );
    if (type == null || !mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => BillFormScreen(docType: type!)));
    AppState.I.changed();
  }

  @override
  Widget build(BuildContext context) {
    final nav = _navs.firstWhere((n) => n.key == _page);
    return Scaffold(
      appBar: AppBar(
        title: Text(nav.title),
        actions: [
          IconButton(
            tooltip: 'My profile',
            icon: const Icon(Icons.account_circle_outlined),
            onPressed: () async {
              await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ProfileScreen()));
              _loadHidden();
            },
          ),
          ValueListenableBuilder<bool>(
            valueListenable: AppState.I.syncing,
            builder: (_, busy, __) => busy
                ? const Padding(padding: EdgeInsets.all(14), child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)))
                : IconButton(
                    tooltip: 'Sync with Google Drive',
                    icon: const Icon(Icons.sync),
                    onPressed: () async {
                      final t = await AppState.I.sync();
                      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
                    },
                  ),
          ),
        ],
      ),
      drawer: Drawer(
        child: SafeArea(
          child: Column(children: [
            ListTile(
              leading: CircleAvatar(
                backgroundColor: Theme.of(context).colorScheme.primary,
                child: const Icon(Icons.person, color: Colors.white),
              ),
              title: Text(Session.displayName, style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(Session.isAdmin ? 'Owner account - tap for profile' : 'ID: ${Session.creatorId} - tap for profile'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () async {
                Navigator.pop(context);
                await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ProfileScreen()));
                _loadHidden();
              },
            ),
            const Divider(),
            Expanded(
              child: ListView(children: [
                for (final n in _allowed)
                  ListTile(
                    leading: Icon(n.icon),
                    title: Text(n.title),
                    selected: _page == n.key,
                    onTap: () {
                      Navigator.pop(context);
                      setState(() => _page = n.key);
                    },
                  ),
              ]),
            ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.logout),
              title: const Text('Sign out'),
              onTap: () {
                Session.logout();
                Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const LoginScreen()));
              },
            ),
          ]),
        ),
      ),
      body: _body(),
      floatingActionButton: ['dashboard', 'invoice', 'quotation', 'draft'].contains(_page)
          ? FloatingActionButton.extended(
              onPressed: _create,
              icon: const Icon(Icons.add),
              label: const Text('New bill'),
            )
          : null,
    );
  }
}

class DashboardPage extends StatefulWidget {
  final void Function(String key) onOpen;
  const DashboardPage({super.key, required this.onOpen});

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  Map<String, int> _counts = {'invoice': 0, 'quotation': 0, 'draft': 0};
  bool _connected = true;

  @override
  void initState() {
    super.initState();
    AppState.I.dataVersion.addListener(_load);
    AppState.I.syncText.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    AppState.I.dataVersion.removeListener(_load);
    AppState.I.syncText.removeListener(_load);
    super.dispose();
  }

  /// Counts are for the current month (older bills are reached from the list's period filter).
  Future<void> _load() async {
    final now = DateTime.now();
    final c = <String, int>{};
    for (final k in ['invoice', 'quotation', 'draft']) {
      final rows = await Store.I.list(k);
      c[k] = rows.where((r) {
        final d = recDate(r);
        return d != null && d.year == now.year && d.month == now.month;
      }).length;
    }
    final conn = await DriveApi.I.isConnected();
    if (mounted) setState(() {
      _counts = c;
      _connected = conn;
    });
  }

  @override
  Widget build(BuildContext context) {
    Widget tile(String key, String title, IconData icon) {
      if (!Session.can(key)) return const SizedBox.shrink();
      final color = colorFor(key);
      return Expanded(
        child: Card(
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => widget.onOpen(key),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(icon, color: color),
                const SizedBox(height: 10),
                Text('${_counts[key] ?? 0}', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: color)),
                Text(title, style: const TextStyle(fontSize: 12)),
              ]),
            ),
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () async {
        await AppState.I.sync();
        await _load();
      },
      child: ListView(padding: const EdgeInsets.all(16), children: [
        Row(children: [
          tile('invoice', 'Invoices', Icons.receipt_long),
          tile('quotation', 'Quotations', Icons.request_quote),
          tile('draft', 'Drafts', Icons.edit_note),
        ]),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 6),
          child: Text('This month - ${kMonths[DateTime.now().month - 1]} ${DateTime.now().year}',
              style: const TextStyle(color: Colors.grey, fontSize: 12)),
        ),
        if (!_connected)
          Card(
            color: Theme.of(context).colorScheme.errorContainer,
            child: ListTile(
              leading: const Icon(Icons.cloud_off),
              title: const Text('Google Drive is not connected'),
              subtitle: const Text('Connect once with the store Google account to sync bills with the PC.'),
              trailing: FilledButton(
                onPressed: () async {
                  await connectDrive(context);
                  _load();
                },
                child: const Text('Connect'),
              ),
            ),
          ),
        ValueListenableBuilder<String>(
          valueListenable: AppState.I.syncText,
          builder: (_, t, __) => Card(
            child: ListTile(
              leading: const Icon(Icons.cloud_sync_outlined),
              title: const Text('Google Drive'),
              subtitle: Text(t.isEmpty ? 'Pull down to sync' : t),
            ),
          ),
        ),
        if (!Session.isAdmin)
          const Padding(
            padding: EdgeInsets.all(8),
            child: Text('You see the bills created with your login.', style: TextStyle(color: Colors.grey, fontSize: 12)),
          ),
      ]),
    );
  }
}
