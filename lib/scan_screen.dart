import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'barcode.dart';
import 'expiry_parser.dart';
import 'expiry_screen.dart';
import 'inventory.dart';
import 'main.dart';
import 'new_product_screen.dart';
import 'scan_camera.dart';
import 'store.dart';
import 'ui.dart';

/// The last product scanned on this screen and what was done with it.
class _Scan {
  _Scan(this.barcode, {this.fromDatabase = false});
  final String barcode;

  /// Its name was just found online, so offer to fix it.
  final bool fromDatabase;
  int qty = 1;
  String? expiry;

  /// The units taken out, in order, so they can be put back.
  final taken = <Lot>[];
}

/// Scanning in ([incoming]) or out of the inventory.
class ScanScreen extends StatefulWidget {
  const ScanScreen(this.services, {super.key, required this.incoming});
  final Services services;
  final bool incoming;
  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> with WidgetsBindingObserver {
  /// A barcode counts again only after it was out of sight this long.
  static const _gone = Duration(seconds: 2);

  /// After a cancel the package is usually still in front of the camera, and
  /// counting it again would undo the cancel.
  static const _goneAfterCancel = Duration(seconds: 6);
  bool _cancelled = false;

  late final ScanCamera _camera = widget.services.camera();
  late final AudioPlayer? _player = widget.services.sounds ? AudioPlayer() : null;
  Store get _store => widget.services.store;
  _Scan? _scan;
  String? _message;
  String? _lastCode;
  DateTime _lastSeen = DateTime(0);

  /// Looking up, naming or taking a photo: new barcodes wait.
  bool _busy = false;
  bool _looking = false;
  bool _reading = false;

  /// The product on screen was scanned again.
  bool _again = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _camera.onBarcode = _onBarcode;
    _player?.setReleaseMode(ReleaseMode.stop).ignore();
    _player?.setAudioContext(AudioContextConfig(focus: AudioContextConfigFocus.mixWithOthers).build()).ignore();
    _camera.start();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _camera.start();
    if (s == AppLifecycleState.paused) _camera.stop();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _camera.dispose();
    _player?.dispose();
    super.dispose();
  }

  void _beep(String sound) {
    HapticFeedback.mediumImpact().ignore();
    _player?.play(AssetSource('sounds/$sound.wav')).ignore();
  }

  Future<void> _onBarcode(String code) async {
    final now = DateTime.now();
    final still = code == _lastCode && now.difference(_lastSeen) < (_cancelled ? _goneAfterCancel : _gone);
    if (_busy && !still) return;
    _lastCode = code;
    _lastSeen = now;
    if (!still) _cancelled = false;
    if (_busy || still || !mounted) return;
    // A package moves out of focus or gets turned to find its date, and then its
    // barcode shows up again. So the product on screen is never counted twice:
    // more units are added with the buttons.
    if (_scan?.barcode == code) {
      HapticFeedback.selectionClick().ignore();
      return setState(() => _again = true);
    }
    widget.incoming ? await _in(code) : _out(code);
  }

  // ---------- in ----------

  Future<void> _in(String code) async {
    _beep('in');
    if (_store.view.products[code]?.name.isNotEmpty ?? false) return _add(_Scan(code));

    setState(() {
      _busy = _looking = true;
      _scan = null;
      _message = null;
    });
    final found = isStoreBarcode(code) ? null : await widget.services.lookup(code);
    if (!mounted) return;
    setState(() => _looking = false);
    var name = found;
    name ??= await Navigator.push<String>(context, MaterialPageRoute(builder: (_) => NewProductScreen(code)));
    _busy = false;
    if (!mounted) return;
    if (name == null) return setState(() {});
    _store.run({'t': 'product', 'b': code, 'name': name, 'auto': found != null});
    _add(_Scan(code, fromDatabase: found != null));
  }

  void _add(_Scan s) {
    _store.run({'t': 'add', 'b': s.barcode, 'qty': 1, 'exp': null});
    setState(() {
      _scan = s;
      _message = null;
      _again = false;
    });
  }

  void _addAnother(String code) {
    _beep('in');
    _add(_Scan(code));
  }

  void _setIn(int n) {
    final s = _scan!, diff = n.clamp(1, 999) - s.qty;
    if (diff == 0) return;
    _store.run({'t': diff > 0 ? 'add' : 'drop', 'b': s.barcode, 'qty': diff.abs(), 'exp': s.expiry});
    setState(() {
      s.qty += diff;
      _again = false;
    });
  }

  Future<void> _photo() async {
    final s = _scan!;
    setState(() => _busy = _reading = true);
    try {
      final photo = await _camera.takePhoto();
      if (!mounted) return photo.delete();
      setState(() => _reading = false);
      final d = await Navigator.push<DateTime>(context,
          MaterialPageRoute(builder: (_) => ExpiryScreen(photo: photo, product: _name(s.barcode), qty: s.qty)));
      photo.delete();
      if (!mounted) return;
      if (d != null && isoDate(d) != s.expiry) {
        _store.run({'t': 'date', 'b': s.barcode, 'qty': s.qty, 'from': s.expiry, 'exp': isoDate(d)});
        s.expiry = isoDate(d);
        _again = false;
      }
    } catch (e) {
      debugPrint('photo failed: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('הצילום לא הצליח. נסו שוב.')));
      }
    } finally {
      if (mounted) {
        setState(() => _busy = _reading = false);
        _camera.resumeScanning();
      }
    }
  }

  Future<void> _rename(String code) async {
    _busy = true;
    final name = await askText(context, 'שם המוצר', _name(code));
    _busy = false;
    if (name != null && name != _name(code)) _store.run({'t': 'product', 'b': code, 'name': name});
  }

  // ---------- out ----------

  void _out(String code) {
    final item = _store.view.item(code);
    if (item == null || item.qty == 0) {
      _beep('error');
      return setState(() {
        _scan = null;
        _message = item == null ? 'המוצר הזה לא רשום במלאי.\nברקוד $code' : '${item.name}: לא נשארו יחידות במלאי.';
      });
    }
    _beep('out');
    final next = _Scan(code)..taken.addAll(_store.run({'t': 'take', 'b': code, 'qty': 1}));
    setState(() {
      _scan = next;
      _message = null;
      _again = false;
    });
  }

  void _setOut(int n) {
    final s = _scan!, diff = n - s.qty;
    _again = false;
    if (diff > 0) {
      final got = _store.run({'t': 'take', 'b': s.barcode, 'qty': diff});
      s.taken.addAll(got);
      setState(() => s.qty += got.fold(0, (a, l) => a + l.qty));
    } else if (diff < 0) {
      _putBack(s, -diff);
      setState(() => s.qty = n);
    }
  }

  void _putBack(_Scan s, int n) {
    while (n > 0 && s.taken.isNotEmpty) {
      final last = s.taken.last;
      final k = n < last.qty ? n : last.qty;
      _store.run({'t': 'add', 'b': s.barcode, 'qty': k, 'exp': last.expiry});
      last.qty -= k;
      if (last.qty == 0) s.taken.removeLast();
      n -= k;
    }
  }

  void _cancel() {
    final s = _scan!;
    if (widget.incoming) {
      _store.run({'t': 'drop', 'b': s.barcode, 'qty': s.qty, 'exp': s.expiry});
    } else {
      _putBack(s, s.qty);
    }
    _lastCode = s.barcode;
    _lastSeen = DateTime.now();
    _cancelled = true;
    setState(() {
      _scan = null;
      _message = widget.incoming ? 'ההכנסה בוטלה.' : 'ההוצאה בוטלה.';
    });
  }

  // ---------- screen ----------

  String _name(String code) => _store.view.item(code)?.name ?? code;

  @override
  Widget build(BuildContext context) {
    final color = widget.incoming ? blue : orange, on = widget.incoming ? Colors.white : ink;
    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: ListenableBuilder(
        listenable: Listenable.merge([_camera, _store]),
        builder: (context, _) => Scaffold(
          appBar: bar(widget.incoming ? 'הכנסה למלאי' : 'הוצאה מהמלאי', bg: color, fg: on, actions: [
            IconButton(
              tooltip: _camera.torch ? 'כיבוי הפנס' : 'הדלקת הפנס',
              onPressed: _camera.state == CameraState.ready ? _camera.toggleTorch : null,
              icon: Icon(_camera.torch ? Icons.flashlight_off_outlined : Icons.flashlight_on_outlined),
            ),
          ]),
          body: SafeArea(
            top: false,
            child: Column(children: [
              Expanded(flex: 9, child: _cameraArea(color)),
              Expanded(flex: 10, child: _panel()),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _cameraArea(Color frame) {
    final problem = switch (_camera.state) {
      CameraState.denied => 'אין הרשאה למצלמה. אשרו אותה בהגדרות הטלפון, תחת האפליקציה "מלאי הבית".',
      CameraState.failed => 'המצלמה לא נפתחה.',
      _ => null,
    };
    if (problem != null) {
      return ColoredBox(
        color: ink,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(problem, textAlign: TextAlign.center, style: text(18, w5, Colors.white)),
              const SizedBox(height: 14),
              BigButton('ניסיון נוסף', height: 50, size: 17, bg: Colors.white, fg: ink, onTap: _camera.start),
            ]),
          ),
        ),
      );
    }
    return Stack(fit: StackFit.expand, children: [
      const ColoredBox(color: ink),
      if (_camera.state == CameraState.ready) _camera.preview(),
      Center(
        child: FractionallySizedBox(
          widthFactor: .72,
          heightFactor: .55,
          child: DecoratedBox(decoration: BoxDecoration(border: Border.all(color: frame, width: 4), borderRadius: BorderRadius.circular(18))),
        ),
      ),
      if (_camera.state == CameraState.starting || _looking || _reading)
        ColoredBox(
          color: ink.withValues(alpha: .6),
          child: Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const CircularProgressIndicator(color: Colors.white),
              const SizedBox(height: 12),
              Text(_looking ? 'מחפש את המוצר במאגר…' : _reading ? 'מחפש תאריך בתמונה…' : 'פותח מצלמה…', style: text(18, w5, Colors.white)),
            ]),
          ),
        ),
    ]);
  }

  Widget _panel() {
    final s = _scan;
    if (s == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(_message ?? 'העבירו את הברקוד מול המצלמה', textAlign: TextAlign.center, style: text(20, w5, _message == null ? muted : ink)),
        ),
      );
    }
    final cancel = TextButton(
      onPressed: _busy ? null : _cancel,
      style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48), foregroundColor: ink),
      child: Text(widget.incoming ? 'ביטול ההכנסה' : 'ביטול ההוצאה', style: text(16, w5)),
    );
    final head = [
      Row(children: [
        Icon(Icons.check_circle, size: 22, color: widget.incoming ? blue : const Color(0xFF7A3D00)),
        const SizedBox(width: 6),
        Expanded(child: Text(widget.incoming ? 'נוסף למלאי' : 'יצא מהמלאי', style: text(16, w6, widget.incoming ? blue : const Color(0xFF7A3D00)))),
        if (s.fromDatabase)
          TextButton(
            onPressed: _busy ? null : () => _rename(s.barcode),
            style: TextButton.styleFrom(minimumSize: const Size(48, 40)),
            child: Text('תיקון שם', style: text(16, w5, blue)),
          ),
      ]),
      Text(_name(s.barcode), maxLines: 2, overflow: TextOverflow.ellipsis, style: text(25, w7)),
    ];
    if (widget.incoming) {
      return FillScroll(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
        bottom: [
          BigButton(s.expiry == null ? 'צילום תאריך תפוגה' : 'צילום תאריך אחר',
              icon: Icons.photo_camera_outlined, onTap: _busy || _camera.state != CameraState.ready ? null : _photo),
          Row(children: [
            if (s.expiry != null)
              Expanded(
                child: TextButton(
                  onPressed: _busy ? null : () => _addAnother(s.barcode),
                  style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  child: Text('עוד יחידה, תאריך אחר', textAlign: TextAlign.center, style: text(16, w5, blue)),
                ),
              ),
            Expanded(child: cancel),
          ]),
        ],
        children: [
          ...head,
          if (_again)
            Text(s.expiry == null ? 'המוצר הזה כבר נספר. לעוד יחידות לחצו על +' : 'המוצר הזה כבר נספר. להוספת יחידות השתמשו בכפתורים', style: text(16, w5, blue))
          else
            Text(s.expiry == null ? 'כוונו את המצלמה לתאריך ולחצו לצילום' : 'תפוגה ${showDate(parseIso(s.expiry!))}. אפשר לסרוק את המוצר הבא',
              style: text(16, s.expiry == null ? FontWeight.w400 : w5, s.expiry == null ? muted : ink)),
          const SizedBox(height: 12),
          QtyStepper(label: 'כמה נכנסו', value: s.qty, onChanged: _setIn),
        ],
      );
    }
    final item = _store.view.item(s.barcode)!;
    final low = item.rank == Rank.low;
    return FillScroll(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
      bottom: [cancel],
      children: [
        ...head,
        if (_again) Text(item.qty == 0 ? 'המוצר הזה כבר נספר' : 'המוצר הזה כבר נספר. לעוד יחידות לחצו על +', style: text(16, w5, const Color(0xFF7A3D00))),
        const SizedBox(height: 12),
        QtyStepper(label: 'כמה יצאו', value: s.qty, max: s.qty + item.qty, onChanged: _setOut),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          decoration: BoxDecoration(color: low ? red : soft, borderRadius: BorderRadius.circular(14)),
          child: Row(children: [
            Text('${item.qty}', style: text(38, w7, low ? Colors.white : ink)),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(item.qty == 0 ? 'אזל מהמלאי' : 'נשארו במלאי', style: text(18, w6, low ? Colors.white : ink)),
                if (item.product.needed)
                  Text(low ? 'מתחת למינימום שקבעתם, ${item.product.min}' : 'המינימום שקבעתם הוא ${item.product.min}', style: text(16, FontWeight.w400, low ? Colors.white : ink)),
              ]),
            ),
          ]),
        ),
      ],
    );
  }
}
