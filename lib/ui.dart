import 'package:material_ui/material_ui.dart';

const ink = Color(0xFF17213A);
const blue = Color(0xFF1746C9);
const orange = Color(0xFFFF9F2E);
const red = Color(0xFFC2132F);
const yellow = Color(0xFFFFE9A8);
const yellowInk = Color(0xFF4A4326);
const soft = Color(0xFFECEFF6);
const muted = Color(0xFF55607A);
const line = Color(0xFFE1E5EE);

TextStyle text(double size, [FontWeight weight = FontWeight.w400, Color color = ink]) =>
    TextStyle(fontSize: size, fontWeight: weight, color: color, height: 1.3);

const w5 = FontWeight.w500, w6 = FontWeight.w600, w7 = FontWeight.w700;

DateTime parseIso(String iso) => DateTime.parse(iso);
String showDate(DateTime d) => '${d.day}.${d.month}.${d.year}';

String unitsText(int n) => n == 1 ? 'יחידה אחת' : '$n יחידות';

/// The line under a product name about its nearest expiry.
String expiryText(String? iso, DateTime now) {
  if (iso == null) return 'בלי תאריך תפוגה';
  final d = parseIso(iso);
  final days = DateTime.utc(d.year, d.month, d.day).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
  final date = showDate(d);
  if (days < 0) return 'פג תוקף ב־$date';
  if (days == 0) return 'פג תוקף היום';
  if (days == 1) return 'תפוגה $date, מחר';
  if (days <= 30) return 'תפוגה $date, בעוד $days ימים';
  return 'תפוגה $date';
}

class BigButton extends StatelessWidget {
  const BigButton(this.label, {super.key, this.icon, required this.onTap, this.bg = blue, this.fg = Colors.white, this.height = 62, this.size = 19});
  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final Color bg, fg;
  final double height, size;

  @override
  Widget build(BuildContext context) => FilledButton(
        onPressed: onTap,
        style: FilledButton.styleFrom(
          backgroundColor: bg,
          foregroundColor: fg,
          disabledBackgroundColor: soft,
          disabledForegroundColor: muted,
          minimumSize: Size.fromHeight(height),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: TextStyle(fontFamily: 'Rubik', fontSize: size, fontWeight: w6),
        ),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          if (icon != null) ...[Icon(icon, size: size + 6), const SizedBox(width: 10)],
          Flexible(child: Text(label, textAlign: TextAlign.center)),
        ]),
      );
}

/// Minus, number, plus. Tapping the number lets you type it.
class QtyStepper extends StatelessWidget {
  const QtyStepper({super.key, required this.label, required this.value, required this.onChanged, this.max = 999, this.bg = soft});
  final String label;
  final int value, max;
  final ValueChanged<int> onChanged;
  final Color bg;

  Widget _button(IconData i, String tip, int next) => IconButton(
        onPressed: next < 1 || next > max ? null : () => onChanged(next),
        tooltip: tip,
        icon: Icon(i, size: 26),
        style: IconButton.styleFrom(
          fixedSize: const Size(52, 52),
          backgroundColor: bg,
          disabledBackgroundColor: bg,
          foregroundColor: ink,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      );

  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(child: Text(label, style: text(17, w5))),
        _button(Icons.add, 'הוספת יחידה', value + 1),
        InkWell(
          onTap: () async {
            final n = await askNumber(context, label, value, max);
            if (n != null && n != value) onChanged(n);
          },
          child: Container(
            constraints: const BoxConstraints(minWidth: 60, minHeight: 52),
            alignment: Alignment.center,
            child: Text('$value', style: text(26, w7)),
          ),
        ),
        _button(Icons.remove, 'הורדת יחידה', value - 1),
      ]);
}

Future<int?> askNumber(BuildContext context, String title, int value, int max) => _ask(
      context,
      title,
      '$value',
      number: true,
      check: (s) {
        final n = int.tryParse(s);
        return n == null || n < 1 || n > max ? 'מספר בין 1 ל־$max' : null;
      },
    ).then((s) => s == null ? null : int.parse(s));

Future<String?> askText(BuildContext context, String title, String value) =>
    _ask(context, title, value, check: (s) => s.isEmpty ? 'צריך לכתוב שם' : null);

Future<String?> _ask(BuildContext context, String title, String value,
        {bool number = false, required String? Function(String) check}) =>
    showDialog<String>(
        context: context, builder: (_) => _AskDialog(title: title, value: value, number: number, check: check));

class _AskDialog extends StatefulWidget {
  const _AskDialog({required this.title, required this.value, required this.number, required this.check});
  final String title, value;
  final bool number;
  final String? Function(String) check;
  @override
  State<_AskDialog> createState() => _AskDialogState();
}

class _AskDialogState extends State<_AskDialog> {
  late final _c = TextEditingController(text: widget.value)
    ..selection = TextSelection(baseOffset: 0, extentOffset: widget.value.length);
  String? _error;

  void _ok() {
    final s = _c.text.trim();
    final e = widget.check(s);
    if (e != null) return setState(() => _error = e);
    Navigator.pop(context, s);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title, style: text(20, w6)),
        content: TextField(
          controller: _c,
          autofocus: true,
          keyboardType: widget.number ? TextInputType.number : TextInputType.text,
          onSubmitted: (_) => _ok(),
          style: text(20, w5),
          decoration: InputDecoration(errorText: _error),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('ביטול')),
          TextButton(onPressed: _ok, child: const Text('אישור')),
        ],
      );
}

AppBar bar(String title, {Color bg = Colors.white, Color fg = ink, List<Widget>? actions}) => AppBar(
      title: Text(title, style: text(22, w6, fg)),
      backgroundColor: bg,
      foregroundColor: fg,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      actions: actions,
    );

/// Content that fills the space with its last child at the bottom, and scrolls
/// when it does not fit (small phones, large text, open keyboard).
class FillScroll extends StatelessWidget {
  const FillScroll({super.key, required this.children, required this.bottom, this.padding = const EdgeInsets.fromLTRB(20, 20, 20, 16)});
  final List<Widget> children, bottom;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (_, box) => SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: box.maxHeight),
            child: Padding(
              padding: padding,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
                  Padding(padding: const EdgeInsets.only(top: 14), child: Column(children: bottom)),
                ],
              ),
            ),
          ),
        ),
      );
}

Future<DateTime?> pickExpiry(BuildContext context, DateTime? initial) {
  final now = DateTime.now();
  final first = DateTime(now.year - 3), last = DateTime(now.year + 15, 12, 31);
  final start = initial ?? now;
  return showDatePicker(
    context: context,
    initialDate: start.isBefore(first) || start.isAfter(last) ? now : start,
    firstDate: first,
    lastDate: last,
    helpText: 'תאריך תפוגה',
  );
}
