import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'inventory.dart';
import 'main.dart';
import 'product_screen.dart';
import 'scan_screen.dart';
import 'settings_screen.dart';
import 'store.dart';
import 'ui.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen(this.services, {super.key});
  final Services services;
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  Store get store => widget.services.store;
  final _query = TextEditingController();
  bool _searching = false;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (store.autoSync) _startPolling();
  }

  /// Other phones may have changed the sheet, so look again every minute.
  void _startPolling() {
    _poll?.cancel();
    scheduleMicrotask(store.sync);
    _poll = Timer.periodic(const Duration(minutes: 1), (_) => store.sync());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (!store.autoSync) return;
    if (s == AppLifecycleState.resumed) _startPolling();
    if (s == AppLifecycleState.paused) _poll?.cancel();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    _query.dispose();
    super.dispose();
  }

  void _go(Widget screen) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => screen));

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: ListenableBuilder(
            listenable: Listenable.merge([store, _query]),
            builder: (context, _) => Column(children: [
              _header(),
              Expanded(child: RefreshIndicator(onRefresh: store.sync, child: _list())),
              const Divider(height: 1, color: line),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                child: Row(children: [
                  Expanded(child: BigButton('הכנסה', icon: Icons.download_rounded, height: 76, size: 21, onTap: () => _go(ScanScreen(widget.services, incoming: true)))),
                  const SizedBox(width: 12),
                  Expanded(child: BigButton('הוצאה', icon: Icons.upload_rounded, height: 76, size: 21, bg: orange, fg: ink, onTap: () => _go(ScanScreen(widget.services, incoming: false)))),
                ]),
              ),
            ]),
          ),
        ),
      );

  Widget _header() {
    final waiting = store.pendingCount;
    final (label, color) = switch (store.status) {
      SyncStatus.notConnected => ('לא מחובר לגיליון', red),
      SyncStatus.syncing => ('מסנכרן עם גוגל שיטס…', muted),
      SyncStatus.synced => ('מסונכרן עם גוגל שיטס', muted),
      SyncStatus.offline => (waiting > 0 ? 'אין חיבור. הפעולות יישלחו כשיחזור' : 'אין חיבור לגיליון', muted),
      SyncStatus.error => ('הגיליון לא עונה כמו שצריך. בדקו את הקישור בהגדרות', red),
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 20, 8),
      child: Row(children: [
        Expanded(
          child: _searching
              ? TextField(
                  controller: _query,
                  autofocus: true,
                  style: text(18, w5),
                  decoration: const InputDecoration(hintText: 'חיפוש מוצר'),
                )
              : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('מלאי הבית', style: text(30, w7)),
                  Text(label, style: text(14, w5, color)),
                ]),
        ),
        IconButton(
          tooltip: _searching ? 'סגירת החיפוש' : 'חיפוש מוצר',
          icon: Icon(_searching ? Icons.close : Icons.search, color: ink, size: 26),
          onPressed: () => setState(() {
            _searching = !_searching;
            _query.clear();
          }),
        ),
        IconButton(
          tooltip: 'הגדרות',
          icon: const Icon(Icons.settings_outlined, color: ink, size: 26),
          onPressed: () => _go(SettingsScreen(store)),
        ),
      ]),
    );
  }

  Widget _list() {
    final q = _query.text.trim().toLowerCase();
    final items = store.view.list().where((i) => i.name.toLowerCase().contains(q) || i.barcode.contains(q)).toList();
    final children = <Widget>[
      if (store.status == SyncStatus.notConnected)
        Container(
          margin: const EdgeInsets.only(bottom: 14),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: soft, borderRadius: BorderRadius.circular(14)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('בינתיים המלאי נשמר רק בטלפון הזה.', style: text(16)),
            const SizedBox(height: 10),
            BigButton('חיבור לגיליון', height: 50, size: 17, onTap: () => _go(SettingsScreen(store))),
          ]),
        ),
      if (items.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 60, horizontal: 20),
          child: Text(q.isEmpty ? 'המלאי ריק.\nלחצו על "הכנסה" וסרקו את המוצר הראשון.' : 'לא נמצא מוצר בשם הזה.',
              textAlign: TextAlign.center, style: text(18, w5, muted)),
        ),
    ];
    for (final (rank, title) in [(Rank.low, 'מתחת למינימום'), (Rank.needed, 'מוצרים נחוצים'), (Rank.other, 'שאר המלאי')]) {
      final group = items.where((i) => i.rank == rank);
      if (group.isEmpty) continue;
      children.add(Padding(padding: const EdgeInsets.fromLTRB(4, 4, 4, 6), child: Text(title, style: text(15, w6))));
      children.addAll(group.map(_row));
      children.add(const SizedBox(height: 10));
    }
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      children: children,
    );
  }

  Widget _row(Item i) {
    final (bg, fg, sub) = switch (i.rank) {
      Rank.low => (red, Colors.white, Colors.white),
      Rank.needed => (yellow, ink, yellowInk),
      Rank.other => (Colors.white, ink, muted),
    };
    final plain = i.rank == Rank.other;
    final details = [
      if (i.qty == 0) 'אזל' else expiryText(i.expiry, DateTime.now()),
      if (!plain) 'מינימום ${i.product.min}',
    ].join(', ');
    return Padding(
      padding: EdgeInsets.only(bottom: plain ? 0 : 6),
      child: Material(
        color: bg,
        shape: plain ? const Border(bottom: BorderSide(color: line)) : RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _go(ProductScreen(store, i.barcode)),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 16, 8),
            child: Row(children: [
              Icon(plain ? Icons.star_border_rounded : Icons.star_rounded, color: plain ? muted : fg, size: 28,
                  semanticLabel: plain ? null : 'מוצר נחוץ'),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(i.name, style: text(17, plain ? w5 : w6, fg)),
                  Text(details, style: text(14, FontWeight.w400, sub)),
                ]),
              ),
              const SizedBox(width: 12),
              Text('${i.qty}', style: text(26, w7, fg)),
            ]),
          ),
        ),
      ),
    );
  }
}
