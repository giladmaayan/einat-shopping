import 'package:material_ui/material_ui.dart';

import 'barcode.dart';
import 'inventory.dart';
import 'ui.dart';

/// Asks for the name of a barcode that is not in the sheet or the database.
/// Pops with the name, or null.
class NewProductScreen extends StatefulWidget {
  const NewProductScreen(this.barcode, {super.key});
  final String barcode;
  @override
  State<NewProductScreen> createState() => _NewProductScreenState();
}

class _NewProductScreenState extends State<NewProductScreen> {
  final _name = TextEditingController();

  void _save() {
    final n = cleanName(_name.text);
    if (n.isNotEmpty) Navigator.pop(context, n);
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shop = isStoreBarcode(widget.barcode);
    return Scaffold(
      appBar: bar('מוצר חדש', bg: blue, fg: Colors.white),
      body: SafeArea(
        child: FillScroll(
          bottom: [
            ListenableBuilder(
              listenable: _name,
              builder: (_, _) => BigButton('שמירה והוספה למלאי', icon: Icons.check, onTap: cleanName(_name.text).isEmpty ? null : _save),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48), foregroundColor: ink),
              child: Text('ביטול', style: text(16, w5)),
            ),
          ],
          children: [
            Text('הברקוד הזה עוד לא מוכר', style: text(26, w7)),
            const SizedBox(height: 4),
            Text(widget.barcode, textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: text(17, w5, muted)),
            const SizedBox(height: 10),
            Text(
              shop
                  ? 'זה ברקוד פנימי של חנות, למשל של מוצר שנשקל במקום. אין אותו במאגר, וחנות אחרת עלולה להשתמש באותו מספר.'
                  : 'חיפשנו במאגר ולא מצאנו. כתבו את השם פעם אחת, ובסריקה הבאה המוצר יזוהה לבד.',
              style: text(17, FontWeight.w400, muted),
            ),
            const SizedBox(height: 22),
            TextField(
              controller: _name,
              autofocus: true,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _save(),
              style: text(20, w5),
              decoration: const InputDecoration(labelText: 'שם המוצר', border: OutlineInputBorder()),
            ),
          ],
        ),
      ),
    );
  }
}
