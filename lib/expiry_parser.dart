/// Finds the expiry date in the text read from a photo of a package.
library;

const _months = {
  'JAN': 1, 'FEB': 2, 'MAR': 3, 'APR': 4, 'MAY': 5, 'JUN': 6,
  'JUL': 7, 'AUG': 8, 'SEP': 9, 'OCT': 10, 'NOV': 11, 'DEC': 12,
};

final _expiryWord = RegExp(r'\b(EXP\w*|BEST|BB[EF]?|B\.B|USE\s*BY|BEFORE)\b');
final _madeWord = RegExp(r'\b(MFG|MFD|PROD\w*|PACKED|PKD|MANUF\w*|PRD)\b');

String isoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

class _Hit {
  _Hit(this.date, this.score);
  final DateTime date;
  final int score;
}

/// Returns the most likely expiry date, or null. Dates are read day first.
/// When a package shows both a production and an expiry date, the later one wins
/// unless a word such as EXP marks one of them.
DateTime? findExpiry(String text, DateTime today) {
  final lines = _fixDigits(text.toUpperCase()).split('\n');
  final hits = <_Hit>[];
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    for (final (date, start, weak) in _datesIn(line, today)) {
      final before = line.substring(0, start);
      final exp = _lastMatch(_expiryWord, before), made = _lastMatch(_madeWord, before);
      var score = weak ? -10 : 0;
      if (exp >= 0 || made >= 0) {
        score += exp > made ? 2 : -2;
      } else if (i > 0 && _datesIn(lines[i - 1], today).isEmpty) {
        if (_expiryWord.hasMatch(lines[i - 1])) score += 1;
        if (_madeWord.hasMatch(lines[i - 1])) score -= 1;
      }
      hits.add(_Hit(date, score));
    }
  }
  if (hits.isEmpty) return null;
  hits.sort((a, b) => a.score != b.score ? b.score - a.score : b.date.compareTo(a.date));
  return hits.first.date;
}

/// Text recognition mixes up O and 0, and I or L and 1. Put the digits back in
/// anything shaped like a date. The length stays the same.
String _fixDigits(String text) => text.replaceAllMapped(
    RegExp(r'(?<![A-Z0-9])[0-9OIL|]{1,4}(?:[ ]*[./\-][ ]*[0-9OIL|]{1,4}){1,2}(?![A-Z0-9])'),
    (m) => RegExp(r'\d').allMatches(m[0]!).length < 2
        ? m[0]!
        : m[0]!.replaceAll('O', '0').replaceAll(RegExp(r'[IL|]'), '1'));

int _lastMatch(RegExp r, String s) {
  final m = r.allMatches(s);
  return m.isEmpty ? -1 : m.last.start;
}

List<(DateTime, int, bool)> _datesIn(String line, DateTime today) {
  final out = <(DateTime, int, bool)>[];
  var rest = line;
  void scan(RegExp r, DateTime? Function(RegExpMatch) read, {bool weak = false}) {
    for (final m in r.allMatches(rest).toList()) {
      final d = read(m);
      if (d == null || !_plausible(d, today)) continue;
      out.add((d, m.start, weak));
      rest = rest.replaceRange(m.start, m.end, '#' * (m.end - m.start));
    }
  }

  const sep = r'\s*[./\-:]\s*';
  scan(RegExp(r'(?<!\d)(20\d\d)' '$sep' r'(\d{1,2})' '$sep' r'(\d{1,2})(?!\d)'),
      (m) => _ymd(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!)));
  scan(RegExp(r'(?<!\d)(\d{1,2})' '$sep' r'(\d{1,2})' '$sep' r'(20\d\d|\d\d)(?!\d)'),
      (m) => _dmy(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!)));
  scan(RegExp(r'(?<!\d)(\d{1,2})[\s./\-]*(JAN|FEB|MAR|APR|MAY|JUN|JUL|AUG|SEP|OCT|NOV|DEC)[A-Z]*[\s./\-]*(20\d\d|\d\d)(?!\d)'),
      (m) => _ymd(_year(int.parse(m[3]!)), _months[m[2]]!, int.parse(m[1]!)));
  scan(RegExp(r'(?<![A-Z])(JAN|FEB|MAR|APR|MAY|JUN|JUL|AUG|SEP|OCT|NOV|DEC)[A-Z]*[\s./\-]*(20\d\d|\d\d)(?!\d)'),
      (m) => _endOfMonth(_year(int.parse(m[2]!)), _months[m[1]]!));
  scan(RegExp(r'(?<!\d)(?<!\d\s*[./\-]\s*)(\d{1,2})\s*[./\-]\s*(20\d\d)(?!\d)'),
      (m) => _endOfMonth(int.parse(m[2]!), int.parse(m[1]!)));
  scan(RegExp(r'(?<!\d)(\d\d)\s+(\d\d)\s+(20\d\d|\d\d)(?!\d)'),
      (m) => _dmy(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!)));
  scan(RegExp(r'(?<!\d)(\d\d)(\d\d)(20\d\d)(?!\d)'),
      (m) => _dmy(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!)));
  // Fresh products often print the day and month only: take the next such day.
  scan(RegExp(r'(?<![\d.,/\-])(\d\d)\s*[./\-]\s*(\d\d)(?![\d%/])'), (m) {
    final d = int.parse(m[1]!), mo = int.parse(m[2]!);
    final thisYear = _ymd(today.year, mo, d);
    if (thisYear == null) return null;
    final recently = today.subtract(const Duration(days: 30));
    return thisYear.isBefore(recently) ? _ymd(today.year + 1, mo, d) : thisYear;
  }, weak: true);
  return out;
}

int _year(int y) => y < 100 ? 2000 + y : y;

DateTime? _dmy(int d, int m, int y) => _ymd(_year(y), m, d) ?? _ymd(_year(y), d, m);

DateTime? _ymd(int y, int m, int d) {
  if (m < 1 || m > 12 || d < 1 || d > 31) return null;
  final t = DateTime(y, m, d);
  return t.month == m ? t : null;
}

DateTime? _endOfMonth(int y, int m) => m < 1 || m > 12 ? null : DateTime(y, m + 1, 0);

bool _plausible(DateTime d, DateTime today) =>
    d.isAfter(DateTime(today.year - 3, today.month, today.day)) &&
    d.isBefore(DateTime(today.year + 15, today.month, today.day));
