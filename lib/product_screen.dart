import 'package:material_ui/material_ui.dart';

import 'expiry_parser.dart';
import 'inventory.dart';
import 'store.dart';
import 'ui.dart';

class ProductScreen extends StatefulWidget {
  const ProductScreen(this.store, this.barcode, {super.key});
  final Store store;
  final String barcode;
  @override
  State<ProductScreen> createState() => _ProductScreenState();
}

class _ProductScreenState extends State<ProductScreen> {
  late final Product _p = widget.store.view.products[widget.barcode] ?? Product();
  late bool _needed = _p.needed;
  late int _min = _p.min;

  void _save() {
    final now = widget.store.view.products[widget.barcode];
    if (now == null || now.needed != _needed || now.min != _min) {
      widget.store.run({'t': 'need', 'b': widget.barcode, 'needed': _needed, 'min': _min});
    }
    Navigator.pop(context);
  }

  Future<void> _rename(Item i) async {
    final name = await askText(context, 'שם המוצר', i.product.name);
    if (name != null && name != i.product.name) {
      widget.store.run({'t': 'product', 'b': widget.barcode, 'name': name});
    }
  }

  Future<void> _changeDate(Lot l) async {
    final e = l.expiry;
    final d = await pickExpiry(context, e == null ? null : parseIso(e));
    if (d == null || isoDate(d) == e) return;
    widget.store.run({'t': 'date', 'b': widget.barcode, 'qty': l.qty, 'from': e, 'exp': isoDate(d)});
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: bar('פרטי מוצר'),
        body: SafeArea(
          child: ListenableBuilder(
            listenable: widget.store,
            builder: (context, _) {
              final i = widget.store.view.item(widget.barcode) ?? Item(widget.barcode, _p, []);
              return FillScroll(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                bottom: [BigButton('שמירה', icon: Icons.check, bg: ink, onTap: _save)],
                children: [
                  Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(i.name, style: text(28, w7)),
                        TextButton.icon(
                          onPressed: () => _rename(i),
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          label: const Text('תיקון שם'),
                          style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(48, 44)),
                        ),
                      ]),
                    ),
                    const SizedBox(width: 12),
                    Text('${i.qty}', semanticsLabel: '${unitsText(i.qty)} במלאי', style: text(64, w7).copyWith(height: 1.05)),
                  ]),
                  const SizedBox(height: 12),
                  Text('לפי תאריך תפוגה', style: text(16, w6)),
                  if (i.lots.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 14), child: Text('אין במלאי', style: text(17, w5, muted))),
                  for (final l in i.lots)
                    InkWell(
                      onTap: () => _changeDate(l),
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 52),
                        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: line))),
                        child: Row(children: [
                          Text(l.expiry == null ? 'הוספת תאריך' : showDate(parseIso(l.expiry!)), style: text(17, l.expiry == null ? w5 : FontWeight.w400, l.expiry == null ? blue : ink)),
                          const SizedBox(width: 8),
                          const Icon(Icons.edit_calendar_outlined, size: 18, color: muted),
                          const Spacer(),
                          Text(unitsText(l.qty), style: text(17, w6)),
                        ]),
                      ),
                    ),
                  const SizedBox(height: 22),
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(color: _needed ? yellow : soft, borderRadius: BorderRadius.circular(18)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      MergeSemantics(
                        child: InkWell(
                          onTap: () => setState(() => _needed = !_needed),
                          child: Row(children: [
                            Icon(_needed ? Icons.star_rounded : Icons.star_border_rounded, color: ink, size: 28),
                            const SizedBox(width: 10),
                            Expanded(child: Text('מוצר נחוץ', style: text(19, w6))),
                            Switch(value: _needed, activeTrackColor: ink, onChanged: (v) => setState(() => _needed = v)),
                          ]),
                        ),
                      ),
                      if (_needed) ...[
                        const SizedBox(height: 14),
                        QtyStepper(label: 'כמות מינימלית', value: _min, bg: Colors.white, onChanged: (v) => setState(() => _min = v)),
                        const SizedBox(height: 14),
                        Text('כשיישארו פחות מ־$_min, המוצר יסומן באדום ויעלה לראש הרשימה.', style: text(16, FontWeight.w400, yellowInk)),
                      ],
                    ]),
                  ),
                ],
              );
            },
          ),
        ),
      );
}
