import 'package:material_ui/material_ui.dart';

import 'scan_camera.dart';
import 'ui.dart';

/// Shows the photo and the date found in it. Pops with the approved date, or
/// null to take another photo.
class ExpiryScreen extends StatefulWidget {
  const ExpiryScreen({super.key, required this.photo, required this.product, required this.qty});
  final ExpiryPhoto photo;
  final String product;
  final int qty;
  @override
  State<ExpiryScreen> createState() => _ExpiryScreenState();
}

class _ExpiryScreenState extends State<ExpiryScreen> {
  late DateTime? _date = widget.photo.date;

  Future<void> _edit() async {
    final d = await pickExpiry(context, _date);
    if (d != null) setState(() => _date = d);
  }

  @override
  Widget build(BuildContext context) {
    final d = _date, p = widget.photo, box = p.box;
    return Scaffold(
      appBar: bar('תאריך תפוגה', bg: blue, fg: Colors.white),
      body: SafeArea(
        child: Column(children: [
          Expanded(
            flex: 10,
            child: ClipRect(
              child: SizedBox.expand(
                child: FittedBox(
                  fit: BoxFit.cover,
                  child: SizedBox.fromSize(
                    size: p.size,
                    child: Stack(children: [
                      Positioned.fill(child: Image(image: p.image, fit: BoxFit.fill, semanticLabel: 'התמונה שצולמה')),
                      if (box != null)
                        Positioned.fromRect(
                          rect: box.inflate(p.size.shortestSide * .015),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              border: Border.all(color: blue, width: p.size.shortestSide * .012),
                              borderRadius: BorderRadius.circular(p.size.shortestSide * .02),
                            ),
                          ),
                        ),
                    ]),
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            flex: 9,
            child: FillScroll(
              bottom: [
                BigButton('שמירה והמשך לסרוק', icon: Icons.check, onTap: d == null ? null : () => Navigator.pop(context, d)),
                const SizedBox(height: 10),
                BigButton('צילום חוזר', icon: Icons.photo_camera_outlined, height: 54, size: 18, bg: soft, fg: ink, onTap: () => Navigator.pop(context)),
              ],
              children: [
                Text('${widget.product}, ${unitsText(widget.qty)}', style: text(16, FontWeight.w400, muted)),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(
                    child: d == null
                        ? Text('לא נמצא תאריך בתמונה', style: text(20, w6))
                        : FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart, child: Text(showDate(d), style: text(40, w7))),
                  ),
                  const SizedBox(width: 12),
                  FilledButton(
                    onPressed: _edit,
                    style: FilledButton.styleFrom(
                      backgroundColor: soft,
                      foregroundColor: ink,
                      minimumSize: const Size(48, 48),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    child: Text(d == null ? 'בחירה ידנית' : 'תיקון ידני', style: text(16, w5)),
                  ),
                ]),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}
