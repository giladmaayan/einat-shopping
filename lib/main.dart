import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'home_screen.dart';
import 'product_lookup.dart';
import 'scan_camera.dart';
import 'store.dart';
import 'ui.dart';

/// What the screens need from outside; tests pass fakes.
class Services {
  Services({required this.store, ScanCamera Function()? camera, Future<String?> Function(String)? lookup, this.sounds = true})
      : camera = camera ?? DeviceCamera.new,
        lookup = lookup ?? lookupProductName;
  final Store store;
  final ScanCamera Function() camera;
  final Future<String?> Function(String barcode) lookup;
  final bool sounds;
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  runApp(InventoryApp(Services(store: Store(await SharedPreferences.getInstance()))));
}

class InventoryApp extends StatelessWidget {
  const InventoryApp(this.services, {super.key});
  final Services services;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'מלאי הבית',
        debugShowCheckedModeBanner: false,
        locale: const Locale('he'),
        supportedLocales: const [Locale('he')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: ThemeData(
          fontFamily: 'Rubik',
          colorScheme: ColorScheme.fromSeed(seedColor: blue, primary: blue, surface: Colors.white, onSurface: ink),
          scaffoldBackgroundColor: Colors.white,
        ),
        builder: (context, child) => MediaQuery.withClampedTextScaling(maxScaleFactor: 1.4, child: child!),
        home: HomeScreen(services),
      );
}
