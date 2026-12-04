import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/record.dart';
import '../core/session.dart';
import '../core/store.dart';
import '../core/util.dart';
import '../widgets/scan_button.dart';
import 'preview_screen.dart';

class _ItemCtl {
  final desc = TextEditingController();
  final hsn = TextEditingController();
  final qty = TextEditingController(text: '1');
  final unit = TextEditingController(text: 'Nos');
  final rate = TextEditingController();
  final disc = TextEditingController();
  final gst = TextEditingController(text: '18');

  _ItemCtl();

  _ItemCtl.from(Map<String, dynamic> m) {
    desc.text = '${m['desc'] ?? ''}';
    hsn.text = '${m['hsn'] ?? ''}';
    qty.text = fmtNum(toD(m['qty']) == 0 ? 1 : toD(m['qty']));
    unit.text = '${m['unit'] ?? ''}';
    rate.text = toD(m['rate']) == 0 ? '' : fmtNum(toD(m['rate']));
    disc.text = toD(m['disc']) == 0 ? '' : fmtNum(toD(m['disc']));
    gst.text = fmtNum(toD(m['gst']));
  }

  Map<String, dynamic> toMap() => {
        'desc': desc.text.trim(),
        'hsn': hsn.text.trim(),
        'qty': toD(qty.text),
        'unit': unit.text.trim(),
        'rate': toD(rate.text),
        'disc': toD(disc.text),
        'gst': toD(gst.text),
      };

  void dispose() {
    for (final c in [desc, hsn, qty, unit, rate, disc, gst]) {
      c.dispose();
    }
  }
}

class BillFormScreen extends StatefulWidget {
  final String docType;
  final Map<String, dynamic>? existing;
  const BillFormScreen({super.key, required this.docType, this.existing});

  @override
  State<BillFormScreen> createState() => _BillFormScreenState();
}

class _BillFormScreenState extends State<BillFormScreen> {
  late Map<String, dynamic> _base;
  final Map<String, TextEditingController> _tc = {};
  final Map<String, String> _vals = {};
  final Map<String, FocusNode> _focus = {};
  final List<_ItemCtl> _items = [];
  final _billNo = TextEditingController();
  late List<FieldDef> _defs;
  bool _gst = false;
  bool _incl = false;
  String _taxType = 'gst';
  Map<String, String> _hdr = Map<String, String>.from(kDefaultHeader);
  bool _saving = false;

  bool get _isNew => widget.existing == null;
  bool get _wasDraft => !_isNew && widget.existing!['status'] == 'draft';
  String get _docType => widget.docType;

  @override
  void initState() {
    super.initState();
    _base = _isNew ? newBill(_docType) : Map<String, dynamic>.from(widget.existing!);
    final rec = Rec(_base);
    final defs = fieldDefs(_docType);
    final known = defs.map((d) => d.key).toSet();
    _defs = [...defs];
    for (final f in rec.fields) {
      final k = '${f['key']}';
      if (!known.contains(k)) {
        _defs.add(FieldDef(k, '${f['label'] ?? k}', '${f['type'] ?? 'text'}', '', '${f['section'] ?? 'extra'}'));
      }
    }
    for (final d in _defs) {
      final v = rec.fv(d.key);
      if (d.type == 'text' || d.type == 'paragraph') {
        _tc[d.key] = TextEditingController(text: _isNew ? (v.isEmpty ? resolveDefault(d.def) : v) : '${rec.field(d.key)?['value'] ?? ''}');
      } else {
        _vals[d.key] = v;
      }
    }
    _gst = rec.gst;
    _incl = _base['price_incl'] == true;
    _taxType = rec.taxType == 'igst' ? 'igst' : 'gst';
    for (final it in rec.items) {
      _items.add(_ItemCtl.from(it));
    }
    if (_items.isEmpty) _items.add(_ItemCtl());
    if (!_isNew && !_wasDraft) _billNo.text = rec.id;
    loadHeader().then((h) {
      if (mounted) setState(() => _hdr = h);
    });
  }

  @override
  void dispose() {
    for (final c in _tc.values) {
      c.dispose();
    }
    for (final f in _focus.values) {
      f.dispose();
    }
    for (final i in _items) {
      i.dispose();
    }
    _billNo.dispose();
    super.dispose();
  }

  String _val(String key) => _tc[key]?.text ?? _vals[key] ?? '';

  /// The bill as a plain record map (same shape the desktop app uses).
  Map<String, dynamic> _collect({required bool draft}) {
    final m = Map<String, dynamic>.from(_base);
    final fields = <Map<String, dynamic>>[];
    for (final d in _defs) {
      final v = _val(d.key).trim();
      if (v.isEmpty) continue;
      fields.add({'key': d.key, 'label': d.label, 'type': d.type, 'section': d.section, 'value': v});
    }
    m['fields'] = fields;
    m['items'] = _items.map((i) => i.toMap()).where((i) => '${i['desc']}'.isNotEmpty).toList();
    m['gst'] = _gst;
    m['tax_type'] = _taxType;
    m['price_incl'] = _gst && _incl;
    m['doc_type'] = _docType;
    m['status'] = draft ? 'draft' : 'final';
    final r = Rec(m);
    m['customer'] = r.fv('r_name');
    m['date'] = r.fv('date');
    m['time'] = r.fv('time');
    m['total'] = calc(r, _hdr).grand;
    m['created'] = (m['created'] ?? '').toString().isEmpty ? DateTime.now().toIso8601String().split('.').first : m['created'];
    return m;
  }

  Calc get _calc => calc(Rec(_collect(draft: true)), _hdr);

  void _msg(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  Future<void> _save({required bool draft}) async {
    if (_saving) return;
    final m = _collect(draft: draft);
    final items = (m['items'] as List);
    if (!draft) {
      final no = _billNo.text.trim();
      if (no.isEmpty) return _msg('Please enter the bill number.');
      if (items.isEmpty) return _msg('Add at least one item.');
      if (await Store.I.billNumberTaken(_docType, no, _wasDraft || _isNew ? null : '${widget.existing!['id']}')) {
        return _msg('Bill number $no is already used.');
      }
      m['id'] = no;
    } else {
      m['id'] = _wasDraft ? '${widget.existing!['id']}' : '';
    }
    setState(() => _saving = true);
    try {
      final saved = await Store.I.save(m);
      if (!_isNew) {
        final oldId = '${widget.existing!['id']}';
        if (_wasDraft && !draft) {
          await Store.I.remove('draft', oldId);
        } else if (!_wasDraft && !draft && oldId != '${saved['id']}') {
          await Store.I.remove(_docType, oldId);
        }
      }
      AppState.I.changed();
      if (!mounted) return;
      if (draft) {
        _msg('Draft saved');
        AppState.I.sync();
        Navigator.of(context).pop();
      } else {
        AppState.I.sync();
        Navigator.of(context).pushReplacement(
            MaterialPageRoute(builder: (_) => PreviewScreen(rec: Map<String, dynamic>.from(saved), uploadAfter: true)));
      }
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        _msg('$e');
      }
    }
  }

  // ------------------------------------------------------------------ pickers
  Future<void> _pickDate(String key) async {
    final cur = DateTime.tryParse(_val(key)) ?? DateTime.now();
    final d = await showDatePicker(context: context, initialDate: cur, firstDate: DateTime(2000), lastDate: DateTime(2100));
    if (d != null) setState(() => _vals[key] = isoDate(d));
  }

  Future<void> _pickTime(String key) async {
    final parts = _val(key).split(':');
    final cur = parts.length >= 2
        ? TimeOfDay(hour: int.tryParse(parts[0]) ?? 0, minute: int.tryParse(parts[1]) ?? 0)
        : TimeOfDay.now();
    final t = await showTimePicker(context: context, initialTime: cur);
    if (t != null) setState(() => _vals[key] = '${two(t.hour)}:${two(t.minute)}');
  }

  Future<void> _pickHsn(_ItemCtl it) async {
    final ready = await Store.I.hsnReady();
    if (!mounted) return;
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _HsnSheet(initial: it.desc.text, ready: ready),
    );
    if (picked != null) setState(() => it.hsn.text = picked);
  }

  Future<void> _pickPreviousItem(_ItemCtl it) async {
    final q = it.desc.text.trim();
    if (q.length < 2) return _msg('Type a few letters of the item name first.');
    final found = await _findPrevItems(q);
    if (!mounted) return;
    if (found.isEmpty) return _msg('No earlier item matches "$q".');
    final pick = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          for (final f in found)
            ListTile(
              title: Text('${f['desc']}'),
              subtitle: Text('HSN ${f['hsn'] ?? ''}   Rate ${fmtNum(toD(f['rate']))}'),
              onTap: () => Navigator.pop(ctx, f),
            ),
        ]),
      ),
    );
    if (pick != null) {
      setState(() {
        it.desc.text = '${pick['desc']}';
        it.hsn.text = '${pick['hsn'] ?? ''}';
        it.unit.text = '${pick['unit'] ?? ''}';
        it.rate.text = toD(pick['rate']) == 0 ? '' : fmtNum(toD(pick['rate']));
        it.gst.text = fmtNum(toD(pick['gst']));
      });
    }
  }

  Future<List<Map<String, dynamic>>> _findPrevItems(String q) async {
    final n = q.toLowerCase();
    final seen = <String>{};
    final out = <Map<String, dynamic>>[];
    for (final kind in ['invoice', 'quotation', 'draft']) {
      for (final r in await Store.I.list(kind, allUsers: true)) {
        for (final i in Rec(r).items) {
          final d = '${i['desc']}';
          if (d.toLowerCase().contains(n) && seen.add(d.toLowerCase())) {
            out.add(i);
            if (out.length >= 15) return out;
          }
        }
      }
    }
    return out;
  }

  void _fillCustomer(Map<String, String> c) {
    setState(() {
      for (final e in c.entries) {
        _tc[e.key]?.text = e.value;
      }
    });
  }

  // ------------------------------------------------------------------ widgets
  FocusNode _fn(String key) => _focus.putIfAbsent(key, () => FocusNode());

  Widget _customerField(FieldDef d) {
    final ctl = _tc[d.key]!;
    return RawAutocomplete<Map<String, String>>(
      textEditingController: ctl,
      focusNode: _fn(d.key),
      displayStringForOption: (o) => o['r_name'] ?? '',
      optionsBuilder: (v) => Store.I.searchCustomers(v.text),
      onSelected: _fillCustomer,
      fieldViewBuilder: (ctx, c, f, _) => TextField(
        controller: c,
        focusNode: f,
        decoration: InputDecoration(labelText: d.label, helperText: 'Type 2 letters to pick an earlier customer'),
        onChanged: (_) => setState(() {}),
      ),
      optionsViewBuilder: (ctx, onSelected, options) => Align(
        alignment: Alignment.topLeft,
        child: Material(
          elevation: 4,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 220, maxWidth: 360),
            child: ListView(
              padding: EdgeInsets.zero,
              shrinkWrap: true,
              children: [
                for (final o in options)
                  ListTile(
                    dense: true,
                    title: Text(o['r_name'] ?? ''),
                    subtitle: Text('${o['r_city'] ?? ''} ${o['r_gstin'] ?? ''}'.trim()),
                    onTap: () => onSelected(o),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _field(FieldDef d) {
    switch (d.type) {
      case 'date':
        return InkWell(
          onTap: () => _pickDate(d.key),
          child: InputDecorator(
            decoration: InputDecoration(
              labelText: d.label,
              suffixIcon: _val(d.key).isEmpty
                  ? const Icon(Icons.calendar_today, size: 18)
                  : IconButton(icon: const Icon(Icons.clear, size: 18), onPressed: () => setState(() => _vals[d.key] = '')),
            ),
            child: Text(_val(d.key).isEmpty ? ' ' : dmy(_val(d.key))),
          ),
        );
      case 'time':
        return InkWell(
          onTap: () => _pickTime(d.key),
          child: InputDecorator(
            decoration: InputDecoration(labelText: d.label, suffixIcon: const Icon(Icons.access_time, size: 18)),
            child: Text(_val(d.key).isEmpty ? ' ' : _val(d.key)),
          ),
        );
      case 'dropdown':
        final opts = d.options.split('|').where((e) => e.isNotEmpty).toList();
        final cur = _val(d.key);
        if (cur.isNotEmpty && !opts.contains(cur)) opts.add(cur);
        return DropdownButtonFormField<String>(
          value: cur.isEmpty ? null : cur,
          isExpanded: true,
          decoration: InputDecoration(labelText: d.label),
          items: [for (final o in opts) DropdownMenuItem(value: o, child: Text(o, overflow: TextOverflow.ellipsis))],
          onChanged: (v) => setState(() => _vals[d.key] = v ?? ''),
        );
      case 'checkbox':
        return CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(d.label),
          value: _val(d.key) == 'true',
          onChanged: (v) => setState(() => _vals[d.key] = v == true ? 'true' : ''),
        );
      default:
        if (d.key == 'r_name') return _customerField(d);
        return TextField(
          controller: _tc[d.key],
          maxLines: d.type == 'paragraph' ? 3 : 1,
          minLines: 1,
          decoration: InputDecoration(labelText: d.label),
        );
    }
  }

  Widget _section(String key) {
    final list = _defs.where((d) => (kSections.containsKey(d.section) ? d.section : 'extra') == key).toList();
    if (list.isEmpty) return const SizedBox.shrink();
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ExpansionTile(
        initiallyExpanded: key == 'meta' || key == 'receiver',
        title: Text(kSections[key]!, style: const TextStyle(fontWeight: FontWeight.w600)),
        childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        children: [
          for (final d in list) Padding(padding: const EdgeInsets.only(bottom: 10), child: _field(d)),
        ],
      ),
    );
  }

  Widget _numField(TextEditingController c, String label, {bool decimal = true}) => TextField(
        controller: c,
        keyboardType: TextInputType.numberWithOptions(decimal: decimal),
        decoration: InputDecoration(labelText: label),
        onChanged: (_) => setState(() {}),
      );

  Widget _itemCard(int index) {
    final it = _items[index];
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(children: [
          Row(children: [
            Text('Item ${index + 1}', style: const TextStyle(fontWeight: FontWeight.w600)),
            const Spacer(),
            if (_items.length > 1)
              IconButton(
                icon: const Icon(Icons.delete_outline),
                onPressed: () => setState(() {
                  _items.removeAt(index).dispose();
                }),
              ),
          ]),
          TextField(
            controller: it.desc,
            decoration: InputDecoration(
              labelText: 'Description',
              suffixIcon: IconButton(
                tooltip: 'Pick from earlier bills',
                icon: const Icon(Icons.history),
                onPressed: () => _pickPreviousItem(it),
              ),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: TextField(
                controller: it.hsn,
                decoration: InputDecoration(
                  labelText: 'HSN / SAC',
                  suffixIcon: IconButton(icon: const Icon(Icons.search), onPressed: () => _pickHsn(it)),
                ),
              ),
            ),
            const SizedBox(width: 8),
            ScanBarcodeButton(onScanned: (code) => _msg('Scanned $code - type the item name in Description')),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: _numField(it.qty, 'Qty')),
            const SizedBox(width: 8),
            Expanded(child: TextField(controller: it.unit, decoration: const InputDecoration(labelText: 'Unit'))),
            const SizedBox(width: 8),
            Expanded(child: _numField(it.rate, 'Rate')),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: _numField(it.disc, 'Disc %')),
            const SizedBox(width: 8),
            if (_gst) Expanded(child: _numField(it.gst, 'GST %')),
            if (!_gst) const Spacer(),
          ]),
        ]),
      ),
    );
  }

  Widget _totals() {
    final c = _calc;
    Widget row(String l, String v, {bool bold = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(children: [
            Text(l, style: TextStyle(fontWeight: bold ? FontWeight.w700 : FontWeight.w400)),
            const Spacer(),
            Text(v, style: TextStyle(fontWeight: bold ? FontWeight.w700 : FontWeight.w400)),
          ]),
        );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(children: [
          row('Sub total', money(c.subtotal)),
          if (c.gst && c.intra) ...[
            row('CGST', money(c.tax / 2)),
            row('SGST', money(c.tax - c.tax / 2)),
          ],
          if (c.gst && !c.intra) row('IGST', money(c.tax)),
          if (c.roundOff != 0) row('Round off', money(c.roundOff)),
          const Divider(),
          row('Grand total', 'Rs ${money(c.grand)}', bold: true),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isInv = _docType == 'invoice';
    return Scaffold(
      appBar: AppBar(title: Text(_isNew ? (isInv ? 'New bill' : 'New quotation') : 'Edit ${widget.existing!['id']}')),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        if (isInv)
          Card(
            margin: const EdgeInsets.only(bottom: 12),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: TextField(
                controller: _billNo,
                decoration: const InputDecoration(labelText: 'Bill number *', helperText: 'Type the number yourself (required for a final bill)'),
              ),
            ),
          )
        else
          Card(
            margin: const EdgeInsets.only(bottom: 12),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: TextField(
                controller: _billNo,
                decoration: const InputDecoration(labelText: 'Quotation number *', helperText: 'Type the number yourself (required when finalising)'),
              ),
            ),
          ),
        Card(
          margin: const EdgeInsets.only(bottom: 12),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(children: [
              SwitchListTile(
                title: const Text('Charge GST'),
                value: _gst,
                onChanged: (v) => setState(() => _gst = v),
              ),
              if (_gst) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'gst', label: Text('CGST + SGST')),
                      ButtonSegment(value: 'igst', label: Text('IGST')),
                    ],
                    selected: {_taxType},
                    onSelectionChanged: (s) => setState(() => _taxType = s.first),
                  ),
                ),
                SwitchListTile(
                  title: const Text('Rates include GST'),
                  value: _incl,
                  onChanged: (v) => setState(() => _incl = v),
                ),
              ],
            ]),
          ),
        ),
        for (final k in ['meta', 'receiver', 'consignee', 'transport']) _section(k),
        const Padding(
          padding: EdgeInsets.fromLTRB(4, 8, 4, 8),
          child: Text('Items', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        ),
        for (var i = 0; i < _items.length; i++) _itemCard(i),
        OutlinedButton.icon(
          onPressed: () => setState(() {
            final n = _ItemCtl();
            if (_items.isNotEmpty) n.gst.text = _items.last.gst.text;
            _items.add(n);
          }),
          icon: const Icon(Icons.add),
          label: const Text('Add item'),
        ),
        const SizedBox(height: 12),
        _totals(),
        const SizedBox(height: 4),
        for (final k in ['notes', 'extra']) _section(k),
        const SizedBox(height: 8),
        Row(children: [
          if (_isNew || _wasDraft)
            Expanded(
              child: OutlinedButton(
                onPressed: _saving || !Session.can('draft', 'write') ? null : () => _save(draft: true),
                child: const Text('Save draft'),
              ),
            ),
          if (_isNew || _wasDraft) const SizedBox(width: 10),
          Expanded(
            child: FilledButton(
              onPressed: _saving ? null : () => _save(draft: false),
              child: Text(_saving ? 'Saving...' : 'Save & preview'),
            ),
          ),
        ]),
        const SizedBox(height: 40),
      ]),
    );
  }
}

class _HsnSheet extends StatefulWidget {
  final String initial;
  final bool ready;
  const _HsnSheet({required this.initial, required this.ready});

  @override
  State<_HsnSheet> createState() => _HsnSheetState();
}

class _HsnSheetState extends State<_HsnSheet> {
  final _q = TextEditingController();
  List<Map<String, String>> _res = [];

  @override
  void initState() {
    super.initState();
    _q.text = widget.initial.length >= 2 ? widget.initial : '';
    if (_q.text.isNotEmpty) _search();
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final r = await Store.I.searchHsn(_q.text);
    if (mounted) setState(() => _res = r);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.75,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              controller: _q,
              autofocus: true,
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search HSN / SAC by code or description'),
              onChanged: (_) => _search(),
            ),
          ),
          if (!widget.ready)
            const Padding(padding: EdgeInsets.all(12), child: Text('The HSN list is still loading - try again in a moment.')),
          Expanded(
            child: ListView.builder(
              itemCount: _res.length,
              itemBuilder: (_, i) {
                final r = _res[i];
                return ListTile(
                  dense: true,
                  title: Text('${r['code']}  (${r['typ']})'),
                  subtitle: Text('${r['descr']}', maxLines: 2, overflow: TextOverflow.ellipsis),
                  onTap: () => Navigator.pop(context, r['code']),
                );
              },
            ),
          ),
        ]),
      ),
    );
  }
}
