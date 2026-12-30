/// Pure inventory logic. [Inventory.applyOp] must behave exactly like applyOp in
/// sheets/Code.gs; test/ops_fixture.json is run against both.
library;

import 'dart:math';

typedef Op = Map<String, dynamic>;

class Product {
  Product({this.name = '', this.needed = false, this.min = 1});
  String name;
  bool needed;
  int min;

  factory Product.fromJson(Map j) => Product(
      name: '${j['name'] ?? ''}', needed: j['needed'] == true, min: (j['min'] as num?)?.toInt() ?? 1);
  Map<String, dynamic> toJson() => {'name': name, 'needed': needed, 'min': min};
}

/// Units of one product that share an expiry date ('yyyy-MM-dd', or null).
class Lot {
  Lot(this.barcode, this.expiry, this.qty);
  final String barcode;
  final String? expiry;
  int qty;

  factory Lot.fromJson(Map j) => Lot('${j['b']}', j['exp'] as String?, (j['qty'] as num).toInt());
  Map<String, dynamic> toJson() => {'b': barcode, 'exp': expiry, 'qty': qty};
}

enum Rank { low, needed, other }

class Item {
  Item(this.barcode, this.product, this.lots);
  final String barcode;
  final Product product;
  final List<Lot> lots;

  String get name => product.name.isEmpty ? barcode : product.name;
  int get qty => lots.fold(0, (s, l) => s + l.qty);
  String? get expiry => lots.isEmpty ? null : lots.first.expiry;
  Rank get rank => !product.needed ? Rank.other : (qty < product.min ? Rank.low : Rank.needed);
}

int compareExpiry(String? a, String? b) {
  if (a == b) return 0;
  if (a == null) return 1;
  if (b == null) return -1;
  return a.compareTo(b);
}

String cleanName(Object? s) {
  final t = '${s ?? ''}'
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceFirst(RegExp(r'^[\s=+\-@]+'), '')
      .trim();
  return t.length > 80 ? t.substring(0, 80) : t;
}

int _whole(Object? v) => (v is num ? v.floor() : int.tryParse('$v') ?? 1).clamp(1, 999);

class Inventory {
  Inventory([Map<String, Product>? products, List<Lot>? lots])
      : products = products ?? {},
        lots = lots ?? [];

  final Map<String, Product> products;
  List<Lot> lots;

  factory Inventory.fromJson(Map j) => Inventory(
        {for (final e in (j['products'] as Map).entries) '${e.key}': Product.fromJson(e.value as Map)},
        [for (final l in j['lots'] as List) Lot.fromJson(l as Map)],
      );
  Map<String, dynamic> toJson() => {
        'products': {for (final e in products.entries) e.key: e.value.toJson()},
        'lots': [for (final l in lots) l.toJson()],
      };
  Inventory copy() => Inventory.fromJson(toJson());

  Item? item(String barcode) {
    final p = products[barcode];
    return p == null ? null : Item(barcode, p, lotsOf(barcode));
  }

  List<Lot> lotsOf(String barcode) => lots.where((l) => l.barcode == barcode).toList()
    ..sort((a, b) => compareExpiry(a.expiry, b.expiry));

  /// What is on the shelf now, plus needed products that ran out.
  List<Item> list() => [for (final b in products.keys) item(b)!]
      .where((i) => i.qty > 0 || i.product.needed)
      .toList()
    ..sort((a, b) {
      final r = a.rank.index - b.rank.index;
      if (r != 0) return r;
      if ((a.qty == 0) != (b.qty == 0)) return a.qty == 0 ? -1 : 1;
      final e = compareExpiry(a.expiry, b.expiry);
      return e != 0 ? e : a.name.compareTo(b.name);
    });

  void _add(String b, String? exp, int qty) {
    for (final l in lots) {
      if (l.barcode == b && l.expiry == exp) {
        l.qty += qty;
        return;
      }
    }
    lots.add(Lot(b, exp, qty));
  }

  int _drop(String b, String? exp, int qty) {
    for (final l in lots) {
      if (l.barcode == b && l.expiry == exp) {
        final n = min(qty, l.qty);
        l.qty -= n;
        lots = lots.where((x) => x.qty > 0).toList();
        return n;
      }
    }
    return 0;
  }

  /// Applies [op]. Returns the units a 'take' removed, so it can be undone.
  List<Lot> applyOp(Op op) {
    final b = '${op['b'] ?? ''}';
    if (b.isEmpty) return [];
    final p = products.putIfAbsent(b, Product.new);
    final exp = op['exp'] as String?;
    final taken = <Lot>[];
    switch (op['t']) {
      case 'product':
        if (op['auto'] != true || p.name.isEmpty) {
          final n = cleanName(op['name']);
          if (n.isNotEmpty) p.name = n;
        }
      case 'need':
        p.needed = op['needed'] == true;
        p.min = _whole(op['min']);
      case 'add':
        _add(b, exp, _whole(op['qty']));
      case 'take':
        var left = _whole(op['qty']);
        for (final l in lotsOf(b)) {
          if (left == 0) break;
          final n = _drop(b, l.expiry, left);
          left -= n;
          if (n > 0) taken.add(Lot(b, l.expiry, n));
        }
      case 'drop':
        _drop(b, exp, _whole(op['qty']));
      case 'date':
        final n = _drop(b, op['from'] as String?, _whole(op['qty']));
        if (n > 0) _add(b, exp, n);
    }
    return taken;
  }
}
