import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'store.dart';
import 'ui.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen(this.store, {super.key});
  final Store store;
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final _url = TextEditingController(text: widget.store.url);
  String? _error;
  bool _tried = false;

  Future<void> _connect() async {
    if (!Store.validUrl(_url.text)) {
      return setState(() => _error = 'הקישור צריך להתחיל ב-script.google.com ולהסתיים ב-exec');
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _error = null;
      _tried = true;
    });
    await widget.store.setUrl(_url.text);
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.store.url));
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('הקישור הועתק')));
  }

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: bar('חיבור לגיליון'),
        body: SafeArea(
          child: ListenableBuilder(
            listenable: widget.store,
            builder: (context, _) {
              final s = widget.store;
              final result = !_tried
                  ? null
                  : switch (s.status) {
                      SyncStatus.syncing => ('מתחבר…', muted),
                      SyncStatus.synced => ('מחובר. המלאי מסונכרן.', blue),
                      SyncStatus.offline => ('אין חיבור לאינטרנט. ננסה שוב אוטומטית.', red),
                      _ => ('הגיליון לא ענה כמו שצריך. בדקו שבפריסה נבחר "כל אחד" תחת מי יכול לגשת.', red),
                    };
              return FillScroll(
                bottom: [
                  BigButton('חיבור', onTap: s.status == SyncStatus.syncing ? null : _connect),
                  if (s.url.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    BigButton('העתקת הקישור לטלפון נוסף', height: 52, size: 17, bg: soft, fg: ink, onTap: _copy),
                  ],
                ],
                children: [
                  Text('הדביקו כאן את הקישור שקיבלתם מהסקריפט של הגיליון. אותו קישור מתאים לכל הטלפונים בבית.', style: text(17)),
                  const SizedBox(height: 18),
                  TextField(
                    controller: _url,
                    textDirection: TextDirection.ltr,
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    minLines: 2,
                    maxLines: 4,
                    decoration: InputDecoration(labelText: 'קישור לסקריפט', errorText: _error, errorMaxLines: 3, border: const OutlineInputBorder()),
                  ),
                  if (result != null) Padding(padding: const EdgeInsets.only(top: 14), child: Text(result.$1, style: text(17, w5, result.$2))),
                  const SizedBox(height: 18),
                  Text('מי שמחזיק בקישור יכול לראות ולעדכן את המלאי. שלחו אותו רק לבני הבית.', style: text(15, FontWeight.w400, muted)),
                ],
              );
            },
          ),
        ),
      );
}
