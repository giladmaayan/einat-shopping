import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:home_inventory/barcode.dart';
import 'package:home_inventory/expiry_parser.dart';
import 'package:home_inventory/inventory.dart';
import 'package:home_inventory/product_lookup.dart';
import 'package:home_inventory/store.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

final fixture = jsonDecode(File('test/ops_fixture.json').readAsStringSync()) as Map;

void main() {
  test('operations give the shared fixture state', () {
    final inv = Inventory();
    final seen = <String>{};
    for (final o in fixture['ops'] as List) {
      if (seen.add(o['id'] as String)) inv.applyOp((o as Map).cast());
    }
    expect(inv.toJson(), fixture['state']);
    expect(inv.item('7290000000015')!.rank, Rank.low);
    expect(inv.list().map((i) => i.qty), [0, 2]);
  });

  test('taking out can be undone lot by lot', () {
    final inv = Inventory({}, [Lot('1', null, 2), Lot('1', '2027-01-01', 1)]);
    final before = inv.copy();
    final taken = inv.applyOp({'t': 'take', 'b': '1', 'qty': 2});
    expect(taken.map((l) => l.expiry), ['2027-01-01', null]);
    for (final l in taken) {
      inv.applyOp({'t': 'add', 'b': '1', 'exp': l.expiry, 'qty': l.qty});
    }
    expect([for (final l in inv.lotsOf('1')) l.toJson()], [for (final l in before.lotsOf('1')) l.toJson()]);
  });

  test('barcodes', () {
    expect(normalizeBarcode('4006381333931'), '4006381333931');
    expect(normalizeBarcode('4006381333932'), isNull);
    expect(normalizeBarcode('036000291452'), '0036000291452');
    expect(normalizeBarcode('96385074'), '96385074');
    expect(normalizeBarcode('04252614', upcE: true), '0042100005264');
    expect(normalizeBarcode('https://x'), isNull);
    expect(isStoreBarcode('2012345678901'), isTrue);
    expect(isStoreBarcode('7290000000015'), isFalse);
  });

  group('expiry', () {
    final today = DateTime(2026, 12, 30);
    const cases = {
      'EXP O1/06/2028': '2028-06-01',
      'EXP 01/O6/2028': '2028-06-01',
      'EXP 01/06/2O28': '2028-06-01',
      'EXP l1/06/2028': '2028-06-11',
      'EXP 1O.1O.27': '2027-10-10',
      'PROD O1/06/2026\nEXP 01/06/2028': '2028-06-01',
      'EXP 14/09/2027': '2027-09-14',
      '14.09.27': '2027-09-14',
      '14 - 9 - 2027 L4471': '2027-09-14',
      '2027-09-14': '2027-09-14',
      '14 SEP 2027': '2027-09-14',
      '14SEP27': '2027-09-14',
      'BEST BEFORE SEPT 2027': '2027-09-30',
      '02/2028': '2028-02-29',
      '12/31/2027': '2027-12-31',
      '14092027': '2027-09-14',
      '14 09 27': '2027-09-14',
      'PROD 01/06/2026\nEXP 01/06/2027': '2027-06-01',
      '01.06.2026\n01.06.2028': '2028-06-01',
      'EXP 01.03.2027 PROD 01.04.2027': '2027-03-01',
      'BEST BEFORE:\n05.02.2027 12:44': '2027-02-05',
      '14.01 07:32': '2027-01-14',
      'MILK 3% 1L\n14/01': '2027-01-14',
    };
    cases.forEach((text, want) => test(text.replaceAll('\n', ' | '), () {
          final d = findExpiry(text, today);
          expect(d == null ? null : isoDate(d), want);
        }));
    for (final text in ['', 'LOT 4471 B', '7290000000015', '31/02/2027', '12:44', 'TEL 03-5551234', '3.5%', '01/01/1999']) {
      test('nothing in "$text"', () => expect(findExpiry(text, today), isNull));
    }
  });

  test('name from Open Food Facts', () {
    expect(nameFromResponse({'product': {'product_name_he': 'במבה', 'product_name': 'Bamba', 'brands': 'אסם,Osem'}}), 'במבה, אסם');
    expect(nameFromResponse({'product': {'product_name': 'Nutella', 'brands': 'Nutella'}}), 'Nutella');
    expect(nameFromResponse({'product': {'product_name': 'במבה', 'product_name_en': 'Bamba'}}), 'במבה');
    expect(nameFromResponse({'product': {'product_name': 'Biscuits Noisettes', 'product_name_en': 'B-ready', 'brands': 'Ferrero Technical Services Srl'}}), 'B-ready');
    expect(nameFromResponse({'product': {'product_name': ''}}), isNull);
    expect(nameFromResponse({'status': 0}), isNull);
  });

  group('sync', () {
    const url = 'https://script.google.com/macros/s/abc/exec';
    Future<Store> store(http.Client c) async {
      SharedPreferences.setMockInitialValues({'url': url});
      return Store(await SharedPreferences.getInstance(), client: c, autoSync: false);
    }

    test('keeps what was scanned while a sync was running, and follows the redirect', () async {
      final server = Inventory();
      late Store s;
      var posts = 0;
      String? reply;
      s = await store(MockClient((r) async {
        if (r.method == 'GET') return http.Response.bytes(utf8.encode(reply!), 200);
        for (final o in jsonDecode(r.body)['ops'] as List) {
          server.applyOp((o as Map).cast());
        }
        reply = jsonEncode({'ok': true, 'state': server.toJson()});
        if (posts++ == 0) s.run({'t': 'add', 'b': '1', 'qty': 1});
        return http.Response('', 302, headers: {'location': 'https://script.googleusercontent.com/x'});
      }));
      s.run({'t': 'add', 'b': '1', 'qty': 2});
      await s.sync();
      expect(posts, 2);
      expect(server.item('1')!.qty, 3);
      expect(s.view.item('1')!.qty, 3);
      expect(s.pendingCount, 0);
      expect(s.status, SyncStatus.synced);
    });

    test('offline work survives a restart', () async {
      final s = await store(MockClient((_) async => throw http.ClientException('offline')));
      s.run({'t': 'add', 'b': '1', 'qty': 2});
      await s.sync();
      expect(s.status, SyncStatus.offline);
      final again = Store(await SharedPreferences.getInstance(), autoSync: false);
      expect(again.view.item('1')!.qty, 2);
      expect(again.pendingCount, 1);
    });

    test('a login page instead of an answer is an error, not data loss', () async {
      final s = await store(MockClient((_) async => http.Response('<html>Sign in</html>', 200)));
      s.run({'t': 'add', 'b': '1', 'qty': 2});
      await s.sync();
      expect(s.status, SyncStatus.error);
      expect(s.pendingCount, 1);
    });

    test('url check', () {
      expect(Store.validUrl(url), isTrue);
      expect(Store.validUrl('https://docs.google.com/spreadsheets/d/x/edit'), isFalse);
    });
  });
}
