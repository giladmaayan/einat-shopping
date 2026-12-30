/**
 * מלאי הבית: הסקריפט שמחבר בין האפליקציה לגיליון.
 * הוראות התקנה: README.md
 *
 * האפליקציה שולחת רשימת פעולות (ops), הסקריפט מבצע אותן לפי הסדר ומחזיר את
 * המלאי המעודכן. לכל פעולה יש מזהה, כך ששליחה חוזרת לא נספרת פעמיים.
 * applyOp כאן ו-applyOp ב-lib/inventory.dart חייבים להתנהג אותו דבר
 * (test/ops_fixture.json בודק את שניהם).
 */
var PRODUCTS = 'מוצרים';
var LOTS = 'יחידות';
var LOG = 'יומן';
var HEAD = {};
HEAD[PRODUCTS] = ['ברקוד', 'שם', 'כמות', 'תפוגה קרובה', 'נחוץ', 'מינימום'];
HEAD[LOTS] = ['ברקוד', 'שם', 'תאריך תפוגה', 'כמות'];
HEAD[LOG] = ['זמן', 'פעולה', 'מוצר', 'כמות', 'תאריך תפוגה', 'מזהה'];
var DATE_FORMAT = 'dd.mm.yyyy';
var LOG_LOOKBACK = 5000;

/** מריצים פעם אחת מתוך העורך: יוצר את הלשוניות ומאשר הרשאות. */
function setup() {
  var ss = SpreadsheetApp.getActiveSpreadsheet();
  [PRODUCTS, LOTS, LOG].forEach(function (n) { sheet_(ss, n); });
}

function doGet() {
  return json_({ ok: true, message: 'home inventory' });
}

function doPost(e) {
  var lock = LockService.getScriptLock();
  try {
    var ops = JSON.parse(e.postData.contents).ops || [];
    lock.waitLock(20000);
    var ss = SpreadsheetApp.getActiveSpreadsheet();
    var state = load_(ss);
    var seen = seenIds_(ss);
    var fresh = ops.filter(function (op) {
      if (!op.id || seen[op.id]) return false;
      seen[op.id] = true;
      return true;
    });
    fresh.forEach(function (op) { applyOp(state, op); });
    save_(ss, state);
    log_(ss, state, fresh);
    SpreadsheetApp.flush();
    return json_({ ok: true, state: state });
  } catch (err) {
    return json_({ ok: false, error: String(err) });
  } finally {
    lock.releaseLock();
  }
}

// ---------- לוגיקת המלאי ----------

function cleanName(s) {
  return String(s == null ? '' : s).replace(/\s+/g, ' ').replace(/^[\s=+\-@]+/, '').trim().slice(0, 80);
}

function whole_(v, min) {
  var n = Math.floor(Number(v));
  return isFinite(n) ? Math.min(999, Math.max(min, n)) : min;
}

function byExpiry(a, b) {
  if (a.exp === b.exp) return 0;
  if (!a.exp) return 1;
  if (!b.exp) return -1;
  return a.exp < b.exp ? -1 : 1;
}

function lotsOf(state, b) {
  return state.lots.filter(function (l) { return l.b === b; }).sort(byExpiry);
}

function addLot(state, b, exp, qty) {
  var hit = state.lots.filter(function (l) { return l.b === b && l.exp === exp; })[0];
  if (hit) hit.qty += qty; else state.lots.push({ b: b, exp: exp, qty: qty });
}

function dropLot(state, b, exp, qty) {
  var hit = state.lots.filter(function (l) { return l.b === b && l.exp === exp; })[0];
  if (!hit) return 0;
  var n = Math.min(qty, hit.qty);
  hit.qty -= n;
  state.lots = state.lots.filter(function (l) { return l.qty > 0; });
  return n;
}

function applyOp(state, op) {
  var b = String(op.b || '');
  if (!b) return;
  var p = state.products[b];
  if (!p) p = state.products[b] = { name: '', needed: false, min: 1 };
  var exp = op.exp || null;
  switch (op.t) {
    case 'product':
      // שם מהמאגר לא דורס שם שכבר קיים בגיליון
      if (!op.auto || !p.name) p.name = cleanName(op.name) || p.name;
      break;
    case 'need':
      p.needed = !!op.needed;
      p.min = whole_(op.min, 1);
      break;
    case 'add':
      addLot(state, b, exp, whole_(op.qty, 1));
      break;
    case 'take':
      var left = whole_(op.qty, 1);
      lotsOf(state, b).forEach(function (l) {
        if (left > 0) left -= dropLot(state, b, l.exp, left);
      });
      break;
    case 'drop':
      dropLot(state, b, exp, whole_(op.qty, 1));
      break;
    case 'date':
      var moved = dropLot(state, b, op.from || null, whole_(op.qty, 1));
      if (moved) addLot(state, b, exp, moved);
      break;
  }
}

function summary(state, b) {
  var p = state.products[b];
  var lots = lotsOf(state, b);
  var qty = lots.reduce(function (s, l) { return s + l.qty; }, 0);
  return { b: b, name: p.name || b, qty: qty, exp: lots.length ? lots[0].exp : null,
    needed: p.needed, min: p.min, rank: p.needed ? (qty < p.min ? 0 : 1) : 2 };
}

// ---------- קריאה וכתיבה לגיליון ----------

function sheet_(ss, name) {
  var sh = ss.getSheetByName(name);
  if (sh) return sh;
  sh = ss.insertSheet(name);
  sh.setRightToLeft(true);
  sh.getRange(1, 1, 1, HEAD[name].length).setValues([HEAD[name]]).setFontWeight('bold');
  sh.setFrozenRows(1);
  return sh;
}

function rows_(ss, name) {
  var sh = sheet_(ss, name);
  var n = sh.getLastRow() - 1;
  return n > 0 ? sh.getRange(2, 1, n, HEAD[name].length).getValues() : [];
}

function load_(ss) {
  var state = { products: {}, lots: [] };
  rows_(ss, PRODUCTS).forEach(function (r) {
    var b = String(r[0]).trim();
    if (b) state.products[b] = { name: cleanName(r[1]), needed: r[4] === true, min: whole_(r[5], 1) };
  });
  rows_(ss, LOTS).forEach(function (r) {
    var b = String(r[0]).trim();
    var qty = Math.floor(Number(r[3]));
    if (!b || !(qty > 0)) return;
    if (!state.products[b]) state.products[b] = { name: cleanName(r[1]), needed: false, min: 1 };
    addLot(state, b, iso_(r[2], ss.getSpreadsheetTimeZone()), qty);
  });
  return state;
}

function iso_(v, tz) {
  if (v instanceof Date) return Utilities.formatDate(v, tz, 'yyyy-MM-dd');
  var m = String(v).trim().match(/^(\d{1,2})[.\/-](\d{1,2})[.\/-](\d{4})$/);
  return m ? m[3] + '-' + ('0' + m[2]).slice(-2) + '-' + ('0' + m[1]).slice(-2) : null;
}

function cell_(iso, tz) {
  return iso ? Utilities.parseDate(iso + ' 12:00', tz, 'yyyy-MM-dd HH:mm') : '';
}

function save_(ss, state) {
  var tz = ss.getSpreadsheetTimeZone();
  var list = Object.keys(state.products).map(function (b) { return summary(state, b); });
  list.sort(function (a, b) { return a.rank - b.rank || (b.rank < 2 ? (b.qty === 0) - (a.qty === 0) : (a.qty === 0) - (b.qty === 0)) || byExpiry(a, b) || (a.name < b.name ? -1 : 1); });
  write_(ss, PRODUCTS, list.map(function (p) {
    return [p.b, p.name, p.qty, cell_(p.exp, tz), p.needed, p.min];
  }), 4, list.map(function (p) {
    return p.rank === 0 ? '#f4b6bd' : p.rank === 1 ? '#ffe9a8' : null;
  }));
  var lots = [];
  list.forEach(function (p) {
    lotsOf(state, p.b).forEach(function (l) { lots.push([p.b, p.name, cell_(l.exp, tz), l.qty]); });
  });
  write_(ss, LOTS, lots, 3);
}

function write_(ss, name, rows, dateCol, colors) {
  var sh = sheet_(ss, name);
  var w = HEAD[name].length;
  var old = sh.getLastRow() - 1;
  if (rows.length) {
    sh.getRange(2, 1, rows.length, 2).setNumberFormat('@');
    sh.getRange(2, dateCol, rows.length, 1).setNumberFormat(DATE_FORMAT);
    var range = sh.getRange(2, 1, rows.length, w);
    range.setValues(rows);
    if (colors) {
      range.setBackgrounds(colors.map(function (c) {
        var line = [];
        for (var i = 0; i < w; i++) line.push(c);
        return line;
      }));
      sh.getRange(2, 5, rows.length, 1).insertCheckboxes();
    }
  }
  if (old > rows.length) {
    var extra = sh.getRange(rows.length + 2, 1, old - rows.length, w);
    extra.clearContent();
    if (colors) extra.setBackground(null).removeCheckboxes();
  }
}

function seenIds_(ss) {
  var sh = sheet_(ss, LOG);
  var n = Math.min(sh.getLastRow() - 1, LOG_LOOKBACK);
  var seen = {};
  if (n > 0) {
    sh.getRange(sh.getLastRow() - n + 1, 6, n, 1).getValues().forEach(function (r) { seen[r[0]] = true; });
  }
  return seen;
}

function log_(ss, state, ops) {
  if (!ops.length) return;
  var sh = sheet_(ss, LOG);
  var tz = ss.getSpreadsheetTimeZone();
  var names = { product: 'שם מוצר', need: 'מוצר נחוץ', add: 'הכנסה', take: 'הוצאה', drop: 'ביטול', date: 'תאריך תפוגה' };
  var rows = ops.map(function (op) {
    var p = state.products[String(op.b)];
    return [new Date(), names[op.t] || String(op.t), (p && p.name) || String(op.b), op.qty || '', cell_(op.exp, tz), String(op.id)];
  });
  var at = sh.getLastRow() + 1;
  sh.getRange(at, 1, rows.length, 1).setNumberFormat('dd.mm.yyyy hh:mm');
  sh.getRange(at, 5, rows.length, 1).setNumberFormat(DATE_FORMAT);
  sh.getRange(at, 6, rows.length, 1).setNumberFormat('@');
  sh.getRange(at, 1, rows.length, 6).setValues(rows);
}

function json_(o) {
  return ContentService.createTextOutput(JSON.stringify(o)).setMimeType(ContentService.MimeType.JSON);
}
