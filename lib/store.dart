import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'inventory.dart';

enum SyncStatus { notConnected, syncing, synced, offline, error }

/// The inventory on this phone. What the screens show is the last state received
/// from the sheet plus the operations that were not sent yet, so the app works
/// offline and several phones can work on one sheet.
class Store extends ChangeNotifier {
  Store(this._prefs, {http.Client? client, this.autoSync = true}) : _client = client ?? http.Client() {
    final saved = _prefs.getString('base');
    if (saved != null) _base = Inventory.fromJson(jsonDecode(saved) as Map);
    _pending = [for (final s in _prefs.getStringList('pending') ?? <String>[]) jsonDecode(s) as Op];
    _rebuild();
    status = url.isEmpty ? SyncStatus.notConnected : SyncStatus.syncing;
  }

  final SharedPreferences _prefs;
  final http.Client _client;
  final bool autoSync;
  final _random = Random.secure();
  Inventory _base = Inventory();
  late List<Op> _pending;
  Inventory view = Inventory();
  late SyncStatus status;
  Timer? _soon;
  Future<void>? _running;

  String get url => _prefs.getString('url') ?? '';
  int get pendingCount => _pending.length;

  static bool validUrl(String s) =>
      RegExp(r'^https://script\.google\.com/(a/macros/[\w.\-]+|macros)/s/[\w\-]+/exec$').hasMatch(s.trim());

  Future<void> setUrl(String s) async {
    await _prefs.setString('url', s.trim());
    await sync();
  }

  /// Applies [op] here at once and queues it for the sheet.
  List<Lot> run(Op op) {
    final o = {...op, 'id': _newId()};
    _pending.add(o);
    final taken = view.applyOp(o);
    _savePending();
    notifyListeners();
    if (autoSync) {
      _soon?.cancel();
      _soon = Timer(const Duration(milliseconds: 1200), sync);
    }
    return taken;
  }

  String _newId() =>
      '${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}-${_random.nextInt(1 << 32).toRadixString(36)}${_random.nextInt(1 << 32).toRadixString(36)}';

  Future<void> sync() => _running ??= _sync().whenComplete(() => _running = null);

  Future<void> _sync() async {
    if (url.isEmpty) return _setStatus(SyncStatus.notConnected);
    _setStatus(SyncStatus.syncing);
    try {
      do {
        final sent = List.of(_pending);
        final reply = await _post(url, jsonEncode({'ops': sent}));
        if (reply is! Map || reply['ok'] != true) return _setStatus(SyncStatus.error);
        _base = Inventory.fromJson(reply['state'] as Map);
        final done = {for (final o in sent) o['id']};
        _pending.removeWhere((o) => done.contains(o['id']));
        await _prefs.setString('base', jsonEncode(_base.toJson()));
        await _savePending();
        _rebuild();
        notifyListeners();
      } while (_pending.isNotEmpty);
      _setStatus(SyncStatus.synced);
    } on FormatException {
      _setStatus(SyncStatus.error);
    } catch (_) {
      _setStatus(SyncStatus.offline);
    }
  }

  /// Apps Script answers a POST with a redirect to the page that holds the result.
  Future<Object?> _post(String to, String body) async {
    final req = http.Request('POST', Uri.parse(to))
      ..followRedirects = false
      ..headers['Content-Type'] = 'application/json'
      ..body = body;
    const limit = Duration(seconds: 40);
    var r = await http.Response.fromStream(await _client.send(req).timeout(limit)).timeout(limit);
    final next = r.headers['location'];
    if (r.statusCode >= 300 && r.statusCode < 400 && next != null) {
      r = await _client.get(Uri.parse(to).resolve(next)).timeout(limit);
    }
    return jsonDecode(utf8.decode(r.bodyBytes));
  }

  void _rebuild() {
    view = _base.copy();
    for (final o in _pending) {
      view.applyOp(o);
    }
  }

  Future<void> _savePending() =>
      _prefs.setStringList('pending', [for (final o in _pending) jsonEncode(o)]);

  void _setStatus(SyncStatus s) {
    status = s;
    notifyListeners();
  }

  @override
  void dispose() {
    _soon?.cancel();
    super.dispose();
  }
}
