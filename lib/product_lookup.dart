import 'dart:convert';

import 'package:http/http.dart' as http;

import 'inventory.dart';

/// Looks a barcode up in Open Food Facts, a free public product database.
/// Returns null when the product is not there or there is no connection.
Future<String?> lookupProductName(String barcode, {http.Client? client}) async {
  final c = client ?? http.Client();
  try {
    final r = await c.get(
      Uri.https('world.openfoodfacts.org', '/api/v2/product/$barcode.json', {
        'fields': 'product_name_he,product_name,product_name_en,brands',
      }),
      headers: {'User-Agent': 'HomeInventory/1.0'},
    ).timeout(const Duration(seconds: 7));
    if (r.statusCode != 200) return null;
    return nameFromResponse(jsonDecode(utf8.decode(r.bodyBytes)));
  } catch (_) {
    return null;
  } finally {
    if (client == null) c.close();
  }
}

String? nameFromResponse(Object? json) {
  final p = json is Map ? json['product'] : null;
  if (p is! Map) return null;
  final names = [
    for (final key in ['product_name_he', 'product_name_en', 'product_name']) cleanName(p[key]),
  ].where((n) => n.isNotEmpty);
  if (names.isEmpty) return null;
  // A Hebrew name is often filled in under another language.
  final name = names.firstWhere(RegExp('[א-ת]').hasMatch, orElse: () => names.first);
  final brand = cleanName('${p['brands'] ?? ''}'.split(',').first);
  // Very long ones are company names, not brands.
  final skip = brand.isEmpty || brand.length > 20 || name.toLowerCase().contains(brand.toLowerCase());
  return skip ? name : cleanName('$name, $brand');
}
