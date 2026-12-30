import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:home_inventory/expiry_parser.dart';
import 'package:home_inventory/inventory.dart';
import 'package:home_inventory/main.dart';
import 'package:home_inventory/scan_camera.dart';
import 'package:home_inventory/store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeCamera extends ScanCamera {
  DateTime? date = DateTime(2027, 9, 14);
  @override
  Future<void> start() async {
    state = CameraState.ready;
    notifyListeners();
  }

  @override
  Future<void> stop() async {}
  @override
  Future<void> toggleTorch() async {}
  @override
  Future<void> resumeScanning() async {}
  @override
  Widget preview() => const ColoredBox(color: Color(0xFF6B5442));
  @override
  Future<ExpiryPhoto> takePhoto() async => ExpiryPhoto(
      image: MemoryImage(kPixel), size: const Size(1080, 1920), date: date, box: const Rect.fromLTWH(240, 900, 600, 110));
}

final kPixel = File('ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-20x20@1x.png').readAsBytesSync();

const corn = '7290000000015', milk = '7290000000022', shop = '2012345678901';
String inDays(int n) => isoDate(DateTime.now().add(Duration(days: n)));

late FakeCamera camera;
late Store store;
late List<String> lookups;

Future<void> open(WidgetTester t, {Map<String, String> database = const {}, Size size = const Size(390, 844), double scale = 1}) async {
  t.view.physicalSize = size * 2;
  t.view.devicePixelRatio = 2;
  t.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  SharedPreferences.setMockInitialValues({'url': 'https://script.google.com/macros/s/x/exec'});
  lookups = [];
  store = Store(await SharedPreferences.getInstance(), autoSync: false)..status = SyncStatus.synced;
  void add(String b, String name, int qty, String? exp, [int? min]) {
    store.run({'t': 'product', 'b': b, 'name': name});
    if (qty > 0) store.run({'t': 'add', 'b': b, 'qty': qty, 'exp': exp});
    if (min != null) store.run({'t': 'need', 'b': b, 'needed': true, 'min': min});
  }

  add(milk, 'חלב עמיד 3%', 2, inDays(15), 4);
  store.run({'t': 'add', 'b': milk, 'qty': 3, 'exp': inDays(90)});
  add('1', 'קפה נמס', 0, null, 1);
  add('2', 'פסטה פנה', 5, inDays(240), 3);
  add('3', 'רסק עגבניות', 4, inDays(9));
  add('4', 'שמן זית כתית מעולה בכבישה קרה, בקבוק 750 מ"ל', 1, null);
  await t.pumpWidget(InventoryApp(Services(
    store: store,
    camera: () => camera = FakeCamera(),
    sounds: false,
    lookup: (b) async {
      lookups.add(b);
      return database[b];
    },
  )));
  await t.pumpAndSettle();
}

Future<void> scan(WidgetTester t, String code) async {
  camera.onBarcode!(code);
  await t.pumpAndSettle();
}

Future<void> tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.tap(f);
  await t.pumpAndSettle();
}

Map<String?, int> lots(String b) => {for (final l in store.view.lotsOf(b)) l.expiry: l.qty};

/// Pictures for looking at the design: SHOTS=dir flutter test test/screens_test.dart
Future<void> shot(WidgetTester t, String name) async {
  final dir = Platform.environment['SHOTS'];
  if (dir != null) await expectLater(find.byType(MaterialApp), matchesGoldenFile('$dir/$name.png'));
}

void main() {
  setUpAll(() async {
    Future<ByteData> read(String p) async => ByteData.sublistView(File(p).readAsBytesSync());
    await (FontLoader('Rubik')..addFont(read('assets/fonts/Rubik.ttf'))).load();
    final root = Platform.environment['FLUTTER_ROOT'];
    final icons = File('$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    if (icons.existsSync()) await (FontLoader('MaterialIcons')..addFont(read(icons.path))).load();
  });

  testWidgets('list order, and the milk that ran low goes up', (t) async {
    await open(t);
    expect(store.view.list().map((i) => i.name).take(3), ['קפה נמס', 'חלב עמיד 3%', 'פסטה פנה']);
    await shot(t, 'home');
    await tap(t, find.text('הוצאה'));
    await scan(t, milk);
    await tap(t, find.byTooltip('הוספת יחידה'));
    expect(lots(milk), {inDays(90): 3});
    expect(find.text('מתחת למינימום שקבעתם, 4'), findsOneWidget);
    await shot(t, 'out');
    await tap(t, find.text('2').first); // type a quantity
    await t.enterText(find.byType(TextField), '4');
    await tap(t, find.text('אישור'));
    expect(lots(milk), {inDays(90): 1});
    await tap(t, find.byTooltip('הורדת יחידה'));
    expect(lots(milk), {inDays(90): 2});
    await tap(t, find.text('ביטול ההוצאה'));
    expect(lots(milk), {inDays(15): 2, inDays(90): 3});
    await tap(t, find.byType(BackButton));
    expect(store.view.item(milk)!.rank, Rank.needed);
  });

  testWidgets('scan in once, set a quantity, photograph the date', (t) async {
    await open(t, database: {corn: 'קורנפלקס'});
    await tap(t, find.text('הכנסה'));
    await shot(t, 'in_empty');
    await scan(t, corn);
    expect(lookups, [corn]);
    expect(find.text('תיקון שם'), findsOneWidget);
    await tap(t, find.byTooltip('הוספת יחידה'));
    await tap(t, find.byTooltip('הוספת יחידה'));
    expect(lots(corn), {null: 3});
    await shot(t, 'in');
    await tap(t, find.text('צילום תאריך תפוגה'));
    expect(find.text('14.9.2027'), findsOneWidget);
    await shot(t, 'expiry');
    await tap(t, find.text('שמירה והמשך לסרוק'));
    expect(lots(corn), {'2027-09-14': 3});
    await tap(t, find.byTooltip('הורדת יחידה'));
    expect(lots(corn), {'2027-09-14': 2});
    await shot(t, 'in_dated');
    await tap(t, find.text('עוד יחידה, תאריך אחר'));
    expect(lots(corn), {'2027-09-14': 2, null: 1});
    await tap(t, find.text('ביטול ההכנסה'));
    expect(lots(corn), {'2027-09-14': 2});
    expect(lookups, [corn]);
  });

  testWidgets('the product on screen is not counted twice', (t) async {
    await open(t);
    await tap(t, find.text('הכנסה'));
    await scan(t, milk);
    await scan(t, milk); // still in view
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 2100)));
    await scan(t, milk); // came back into view
    expect(store.view.item(milk)!.qty, 6);
    expect(find.textContaining('כבר נספר'), findsOneWidget);
    expect(lookups, isEmpty);
  });

  testWidgets('one package held in front of the camera leaves once', (t) async {
    await open(t);
    await tap(t, find.text('הוצאה'));
    await scan(t, '4'); // the last one
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 2100)));
    await scan(t, '4');
    expect(store.view.item('4')!.qty, 0);
    expect(find.text('אזל מהמלאי'), findsOneWidget);
    await scan(t, milk);
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 2100)));
    await scan(t, milk);
    expect(store.view.item(milk)!.qty, 4);
    expect(find.textContaining('כבר נספר'), findsOneWidget);
    await scan(t, '2');
    await scan(t, milk); // a different product was scanned in between
    expect(store.view.item(milk)!.qty, 3);
  });

  testWidgets('a cancelled package is not counted again while it is still there', (t) async {
    await open(t);
    await tap(t, find.text('הכנסה'));
    await scan(t, milk);
    await tap(t, find.text('ביטול ההכנסה'));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 2100)));
    await scan(t, milk);
    expect(store.view.item(milk)!.qty, 5);
    await scan(t, '2');
    await scan(t, milk); // on purpose, after another product
    expect(store.view.item(milk)!.qty, 6);
  });

  testWidgets('unknown barcode asks for a name, shop barcode skips the database', (t) async {
    await open(t);
    await tap(t, find.text('הכנסה'));
    await scan(t, corn);
    expect(lookups, [corn]);
    expect(find.text('הברקוד הזה עוד לא מוכר'), findsOneWidget);
    await shot(t, 'new');
    await t.enterText(find.byType(TextField), 'חומוס יבש');
    await t.pump();
    await tap(t, find.text('שמירה והוספה למלאי'));
    expect(store.view.item(corn)!.name, 'חומוס יבש');
    expect(store.view.item(corn)!.qty, 1);
    await scan(t, shop);
    expect(lookups, [corn]);
    await tap(t, find.text('ביטול'));
    expect(store.view.item(shop), isNull);
  });

  testWidgets('taking out what is not there changes nothing', (t) async {
    await open(t);
    final before = store.pendingCount;
    await tap(t, find.text('הוצאה'));
    await scan(t, corn);
    expect(find.textContaining('לא רשום במלאי'), findsOneWidget);
    await scan(t, '1');
    expect(find.textContaining('לא נשארו יחידות'), findsOneWidget);
    expect(store.pendingCount, before);
  });

  testWidgets('no date in the photo: choose by hand', (t) async {
    await open(t);
    await tap(t, find.text('הכנסה'));
    await scan(t, '3');
    camera.date = null;
    await tap(t, find.text('צילום תאריך תפוגה'));
    expect(find.text('לא נמצא תאריך בתמונה'), findsOneWidget);
    await tap(t, find.text('בחירה ידנית'));
    await shot(t, 'picker');
    await tap(t, find.text('אישור'));
    await tap(t, find.text('שמירה והמשך לסרוק'));
    expect(lots('3'), {inDays(9): 4, inDays(0): 1});
  });

  testWidgets('mark a product as needed with a minimum', (t) async {
    await open(t);
    await tap(t, find.text('רסק עגבניות'));
    await tap(t, find.byType(Switch));
    for (var i = 0; i < 4; i++) {
      await tap(t, find.byTooltip('הוספת יחידה'));
    }
    await shot(t, 'product');
    await tap(t, find.text('שמירה'));
    expect(store.view.item('3')!.rank, Rank.low);
    expect(store.view.list()[1].name, 'רסק עגבניות');
  });

  testWidgets('settings refuse a link to the sheet itself', (t) async {
    await open(t);
    await tap(t, find.byTooltip('הגדרות'));
    await shot(t, 'settings');
    await t.enterText(find.byType(TextField), 'https://docs.google.com/spreadsheets/d/x/edit');
    await tap(t, find.text('חיבור'));
    expect(find.textContaining('script.google.com'), findsWidgets);
  });

  testWidgets('small phone with large text does not overflow', (t) async {
    await open(t, size: const Size(320, 568), scale: 1.4, database: {corn: 'קורנפלקס'});
    await tap(t, find.text('הכנסה'));
    await scan(t, corn);
    await tap(t, find.text('צילום תאריך תפוגה'));
    await tap(t, find.text('שמירה והמשך לסרוק'));
    await shot(t, 'small');
    await tap(t, find.byType(BackButton));
    await tap(t, find.text('הוצאה'));
    await scan(t, milk);
  });
}
