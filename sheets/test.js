// node sheets/test.js : runs Code.gs against a small in-memory spreadsheet.
const fs = require('fs'), vm = require('vm'), assert = require('assert'), path = require('path');
const chain = new Proxy(function () {}, { get: () => () => chain });
class Sheet {
  constructor() { this.d = []; }
  setRightToLeft() {} setFrozenRows() {}
  getLastRow() { let n = this.d.length; while (n && this.d[n - 1].every((v) => v === '' || v == null)) n--; return n; }
  getRange(r, c, h, w) {
    const s = this;
    return {
      getValues: () => Array.from({ length: h }, (_, i) => Array.from({ length: w }, (_, j) => s.d[r - 1 + i]?.[c - 1 + j] ?? '')),
      setValues(v) {
        assert.equal(v.length, h); v.forEach((x) => assert.equal(x.length, w));
        v.forEach((x, i) => x.forEach((y, j) => { (s.d[r - 1 + i] ??= [])[c - 1 + j] = y; })); return chain;
      },
      clearContent() { for (let i = 0; i < h; i++) for (let j = 0; j < w; j++) if (s.d[r - 1 + i]) s.d[r - 1 + i][c - 1 + j] = ''; return chain; },
      setNumberFormat: () => chain, setBackgrounds: () => chain, setBackground: () => chain, insertCheckboxes: () => chain,
    };
  }
}
const sheets = {};
const ss = { getSheetByName: (n) => sheets[n], insertSheet: (n) => (sheets[n] = new Sheet()), getSpreadsheetTimeZone: () => 'x' };
const g = {
  SpreadsheetApp: { getActiveSpreadsheet: () => ss, flush() {} },
  LockService: { getScriptLock: () => ({ waitLock() {}, releaseLock() {} }) },
  ContentService: { MimeType: {}, createTextOutput: (t) => ({ setMimeType: () => t }) },
  Utilities: { formatDate: (d) => d.toISOString().slice(0, 10), parseDate: (s) => new vmDate(s.slice(0, 10) + 'T12:00Z') },
};
const ctx = vm.createContext(g);
const vmDate = vm.runInContext('Date', ctx);
vm.runInContext(fs.readFileSync(path.join(__dirname, 'Code.gs'), 'utf8'), ctx);
const post = (ops) => { const r = JSON.parse(ctx.doPost({ postData: { contents: JSON.stringify({ ops }) } })); assert(r.ok, r.error); return r.state; };
const byKey = (s) => ({ products: s.products, lots: s.lots.map((l) => JSON.stringify(l)).sort() });
const same = (a, b) => assert.deepStrictEqual(byKey(a), byKey(b));

const f = JSON.parse(fs.readFileSync(path.join(__dirname, '../test/ops_fixture.json'), 'utf8'));
ctx.setup();
same(post(f.ops), f.state);
same(post(f.ops), f.state); // resending changes nothing
same(post([]), f.state); // round trip through the sheet
assert.equal(sheets['יומן'].getLastRow(), 14);
assert.equal(sheets['מוצרים'].d[1][1], 'טונה'); // both low; the one that ran out comes first
// one operation at a time, going through the sheet each time
for (const k in sheets) delete sheets[k];
let s; for (const o of f.ops) s = post([o]);
same(s, f.state);
// rows typed by hand
sheets['יחידות'].d.push([123, 'ידני', '5.3.2028', 2]);
s = post([]);
assert.deepStrictEqual(s.lots.find((l) => l.b === '123'), { b: '123', exp: '2028-03-05', qty: 2 });
assert.equal(s.products['123'].name, 'ידני');
console.log('sheet script: ok');
