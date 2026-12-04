import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/record.dart';
import '../core/session.dart';
import '../core/store.dart';
import '../core/util.dart';
import '../theme.dart';
import 'bill_form_screen.dart';
import 'preview_screen.dart';

/// List of invoices / quotations / drafts. Normal users only get their own bills (filtered in [Store.list]);
/// the super user sees everything with a "Created by" label.
class RecordsScreen extends StatefulWidget {
  final String kind;
  const RecordsScreen({super.key, required this.kind});

  @override
  State<RecordsScreen> createState() => _RecordsScreenState();
}

class _RecordsScreenState extends State<RecordsScreen> {
  List<Map<String, dynamic>> _rows = [];
  String _q = '';
  bool _loading = true;
  String _label = 'This month';
  DateTime? _from; // inclusive
  DateTime? _to; // exclusive

  void _preset(String which, [DateTime? month]) {
    final now = DateTime.now();
    final first = DateTime(now.year, now.month, 1);
    switch (which) {
      case 'this':
        _label = 'This month';
        _from = first;
        _to = DateTime(now.year, now.month + 1, 1);
        break;
      case 'last':
        _label = 'Last month';
        _from = DateTime(now.year, now.month - 1, 1);
        _to = first;
        break;
      case 'last3':
        _label = 'Last 3 months';
        _from = DateTime(now.year, now.month - 2, 1);
        _to = DateTime(now.year, now.month + 1, 1);
        break;
      case 'month':
        _label = '${kMonths[month!.month - 1]} ${month.year}';
        _from = DateTime(month.year, month.month, 1);
        _to = DateTime(month.year, month.month + 1, 1);
        break;
      default:
        _label = 'All records';
        _from = null;
        _to = null;
    }
  }

  @override
  void initState() {
    super.initState();
    _preset('this');
    AppState.I.dataVersion.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    AppState.I.dataVersion.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final r = await Store.I.list(widget.kind);
    if (mounted) setState(() {
      _rows = r;
      _loading = false;
    });
  }

  String _creator(Map<String, dynamic> r) {
    final c = '${r['created_by'] ?? ''}';
    return c.isEmpty ? 'Super user' : c;
  }

  List<Map<String, dynamic>> get _shown {
    final q = _q.trim().toLowerCase();
    if (q.isNotEmpty) {
      // searching looks through every record, not just the chosen period
      return _rows.where((r) {
        final hay = '${r['id']} ${r['customer']} ${r['date']} ${r['total']} ${_creator(r)}'.toLowerCase();
        return hay.contains(q);
      }).toList();
    }
    return _rows.where((r) {
      if (_from == null) return true;
      final d = recDate(r);
      if (d == null) return false;
      return !d.isBefore(_from!) && d.isBefore(_to!);
    }).toList();
  }

  Future<void> _pickPeriod() async {
    final months = <String>{};
    for (final r in _rows) {
      final d = recDate(r);
      if (d != null) months.add('${d.year}-${two(d.month)}');
    }
    final list = months.toList()..sort((a, b) => b.compareTo(a));
    final pick = await showModalBottomSheet<List<dynamic>>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.7),
          child: ListView(shrinkWrap: true, children: [
            const Padding(padding: EdgeInsets.all(16), child: Text('Show bills from', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
            for (final o in const [['this', 'This month'], ['last', 'Last month'], ['last3', 'Last 3 months'], ['all', 'All records']])
              ListTile(title: Text(o[1]), onTap: () => Navigator.pop(ctx, [o[0]])),
            if (list.isNotEmpty) const Divider(),
            for (final m in list)
              ListTile(
                title: Text('${kMonths[int.parse(m.split('-')[1]) - 1]} ${m.split('-')[0]}'),
                onTap: () => Navigator.pop(ctx, ['month', DateTime(int.parse(m.split('-')[0]), int.parse(m.split('-')[1]), 1)]),
              ),
          ]),
        ),
      ),
    );
    if (pick == null) return;
    setState(() => _preset('${pick[0]}', pick.length > 1 ? pick[1] as DateTime : null));
  }

  Future<void> _open(Map<String, dynamic> r) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => PreviewScreen(rec: Map<String, dynamic>.from(r))));
    _load();
  }

  Future<void> _edit(Map<String, dynamic> r) async {
    await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => BillFormScreen(docType: '${r['doc_type'] ?? 'invoice'}', existing: Map<String, dynamic>.from(r))));
    AppState.I.changed();
  }

  Future<void> _delete(Map<String, dynamic> r) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete?'),
        content: Text('Delete ${r['id']}? It will be removed from Google Drive sync on all devices.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    await Store.I.remove(widget.kind, '${r['id']}');
    AppState.I.changed();
    AppState.I.sync();
  }

  @override
  Widget build(BuildContext context) {
    final color = colorFor(widget.kind);
    final canWrite = Session.can(widget.kind, 'write');
    final rows = _shown;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
        child: TextField(
          decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search all bills: number, customer, date...'),
          onChanged: (v) => setState(() => _q = v),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
        child: Row(children: [
          ActionChip(
            avatar: const Icon(Icons.calendar_month, size: 18),
            label: Text(_q.trim().isNotEmpty ? 'Searching all records' : _label),
            onPressed: _pickPeriod,
          ),
          const SizedBox(width: 8),
          Text('${rows.length} bill(s)', style: const TextStyle(color: Colors.grey, fontSize: 12)),
        ]),
      ),
      Expanded(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: () async {
                  await AppState.I.sync();
                  await _load();
                },
                child: rows.isEmpty
                    ? ListView(children: const [SizedBox(height: 120), Center(child: Text('Nothing in this period. Tap the month chip to see older bills.', textAlign: TextAlign.center))])
                    : ListView.builder(
                        padding: const EdgeInsets.only(bottom: 90),
                        itemCount: rows.length,
                        itemBuilder: (_, i) {
                          final r = rows[i];
                          final total = toD(r['total']);
                          return Card(
                            margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                            child: ListTile(
                              onTap: () => _open(r),
                              leading: CircleAvatar(
                                backgroundColor: color.withOpacity(0.15),
                                child: Icon(Icons.description_outlined, color: color),
                              ),
                              title: Text('${r['id']}  -  ${r['customer'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis),
                              subtitle: Text(
                                '${dmy('${r['date'] ?? ''}')}  ${r['gst'] == true ? '(GST)' : ''}'
                                '${Session.isAdmin ? '\nCreated by: ${_creator(r)}' : ''}',
                              ),
                              isThreeLine: Session.isAdmin,
                              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                                Text('Rs ${money(total)}', style: const TextStyle(fontWeight: FontWeight.w600)),
                                PopupMenuButton<String>(
                                  onSelected: (v) {
                                    if (v == 'view') _open(r);
                                    if (v == 'edit') _edit(r);
                                    if (v == 'delete') _delete(r);
                                  },
                                  itemBuilder: (_) => [
                                    const PopupMenuItem(value: 'view', child: Text('Preview / share')),
                                    if (canWrite) const PopupMenuItem(value: 'edit', child: Text('Edit')),
                                    if (canWrite) const PopupMenuItem(value: 'delete', child: Text('Delete')),
                                  ],
                                ),
                              ]),
                            ),
                          );
                        },
                      ),
              ),
      ),
    ]);
  }
}
