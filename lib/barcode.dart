/// Barcode numbers. The same product must always give the same number, whatever
/// phone read it: iPhones report UPC-A as EAN-13 with a leading zero.
library;

/// Returns the canonical barcode, or null when the check digit is wrong (a misread).
String? normalizeBarcode(String raw, {bool upcE = false}) {
  var s = raw.trim();
  if (!RegExp(r'^\d+$').hasMatch(s)) return null;
  if (upcE) {
    if (s.length != 8) return null;
    s = _expandUpcE(s);
  }
  if (s.length == 12) s = '0$s';
  if (s.length != 13 && s.length != 8) return null;
  return _checkDigitOk(s) ? s : null;
}

bool _checkDigitOk(String s) {
  var sum = 0;
  for (var i = 0; i < s.length - 1; i++) {
    final fromRight = s.length - 2 - i;
    sum += int.parse(s[i]) * (fromRight.isEven ? 3 : 1);
  }
  return (10 - sum % 10) % 10 == int.parse(s[s.length - 1]);
}

String _expandUpcE(String s) {
  final n = s[0], d = s.substring(1, 7), c = s[7], last = d[5];
  final body = switch (last) {
    '0' || '1' || '2' => '${d.substring(0, 2)}${last}0000${d.substring(2, 5)}',
    '3' => '${d.substring(0, 3)}00000${d.substring(3, 5)}',
    '4' => '${d.substring(0, 4)}00000${d[4]}',
    _ => '${d.substring(0, 5)}0000$last',
  };
  return '$n$body$c';
}

/// Numbers a shop gives itself (weighed or packed in store). They are not unique
/// between shops, so they are never looked up online.
bool isStoreBarcode(String b) =>
    b.length == 13 ? RegExp(r'^(2|02|04)').hasMatch(b) : RegExp(r'^[02]').hasMatch(b);
