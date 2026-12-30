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
  for (final key in ['product_name_he', 'product_name', 'product_name_en']) {
    final name = cleanName(p[key]);
    if (name.isEmpty) continue;
    final brand = cleanName('${p['brands'] ?? ''}'.split(',').first);
    return brand.isEmpty || name.toLowerCase().contains(brand.toLowerCase())
        ? name
        : cleanName('$name, $brand');
  }
  return null;
}
