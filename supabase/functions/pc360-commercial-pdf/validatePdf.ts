// Structural admission check for PDF uploads. No content rendering, scripts,
// external resources or decryption. All counters and caches are per request.
const MiB = 1024 * 1024;
type Ref = { id: number; gen: number };
type Dict = Map<string, Value>;
type Value = string | number | Ref | Dict | Value[];
type Row = { kind: number; a: number; b: number };
type Budget = { tokens: number; scanned: number; expanded: number; streams: number; rows: number };
type Obj = { value: Value; payload?: Uint8Array; end: number };

function requirePdf(ok: unknown): asserts ok {
  if (!ok) throw new Error("Invalid or unsupported PDF");
}
function integer(v: unknown, max = 10_000_000): number {
  requirePdf(typeof v === "number" && Number.isSafeInteger(v) && v >= 0 && v <= max);
  return v;
}
function dict(v: Value | undefined): Dict {
  requirePdf(v instanceof Map);
  return v;
}
function ref(v: Value | undefined): Ref {
  requirePdf(typeof v === "object" && v !== null && "id" in v);
  return v;
}
function isSpace(c: number): boolean {
  return c === 0 || c === 9 || c === 10 || c === 12 || c === 13 || c === 32;
}
function delim(c: number): boolean {
  return isSpace(c) || c === 37 || c === 40 || c === 41 || c === 47 ||
    c === 60 || c === 62 || c === 91 || c === 93;
}

// Parse only PDF syntax. Binary stream data is addressed by byte offset, never
// searched for keywords. Quoted strings and comments cannot supply dictionary keys.
class Cursor {
  s: string;
  i: number;
  budget: Budget;
  constructor(s: string, i: number, budget: Budget) {
    this.s = s; this.i = i; this.budget = budget;
  }
  skip() {
    const s = this.s, start = this.i;
    while (this.i < s.length) {
      if (isSpace(s.charCodeAt(this.i))) { this.i++; continue; }
      if (s[this.i] !== "%") break;
      while (this.i < s.length && s[this.i] !== "\n" && s[this.i] !== "\r") this.i++;
    }
    requirePdf((this.budget.scanned -= this.i - start) >= 0);
  }
  word(): string {
    requirePdf(--this.budget.tokens >= 0);
    this.skip();
    const s = this.s, start = this.i, c = s[this.i++];
    requirePdf(c !== undefined);
    if (c === "(") {
      let depth = 1;
      while (depth) {
        requirePdf(this.i < s.length && depth <= 64);
        const ch = s[this.i++];
        if (ch === "\\") this.i++;
        else if (ch === "(") depth++;
        else if (ch === ")") depth--;
      }
      requirePdf((this.budget.scanned -= this.i - start) >= 0);
      return "()";
    }
    if (c === "<" || c === ">") {
      if (s[this.i] === c) { this.i++; return c + c; }
      requirePdf(c === "<");
      const end = s.indexOf(">", this.i);
      requirePdf(end >= 0 && (this.budget.scanned -= end - start) >= 0);
      requirePdf(/^[\da-fA-F\x00\t\n\f\r ]*$/.test(s.slice(this.i, end)));
      this.i = end + 1;
      return "()";
    }
    if (c === "[" || c === "]") return c;
    while (this.i < s.length && !delim(s.charCodeAt(this.i))) this.i++;
    requirePdf(this.i - start <= 512 && (this.budget.scanned -= this.i - start) >= 0);
    const token = s.slice(start, this.i);
    return c === "/" ? token.replace(/#([\da-fA-F]{2})/g, (_, hex) => String.fromCharCode(parseInt(hex, 16))) : token;
  }
  uint(max = 10_000_000): number {
    const word = this.word();
    requirePdf(/^\d+$/.test(word));
    return integer(Number(word), max);
  }
  value(depth = 0): Value {
    requirePdf(depth <= 48);
    const w = this.word();
    if (w === "<<") {
      const obj: Dict = new Map();
      for (;;) {
        const key = this.word();
        if (key === ">>") return obj;
        requirePdf(key.startsWith("/") && !obj.has(key) && obj.size < 8192);
        obj.set(key, this.value(depth + 1));
      }
    }
    if (w === "[") {
      const arr: Value[] = [];
      for (;;) {
        this.skip();
        if (this.s[this.i] === "]") { this.i++; return arr; }
        requirePdf(arr.length < 65536);
        arr.push(this.value(depth + 1));
      }
    }
    if (w.startsWith("/") || w === "()" || w === "true" || w === "false" || w === "null") return w;
    requirePdf(/^[+-]?(?:\d+\.?\d*|\.\d+)$/.test(w) && Number.isFinite(Number(w)));
    const n = Number(w);
    if (/^\d+$/.test(w)) {
      const save = this.i;
      this.skip();
      const next = this.s.charCodeAt(this.i);
      if (next >= 48 && next <= 57) {
        const gen = this.word();
        this.skip();
        if (/^\d+$/.test(gen) && this.s[this.i] === "R" && this.word() === "R") {
          requirePdf(n > 0);
          return { id: integer(n), gen: integer(Number(gen), 65535) };
        }
      }
      this.i = save;
    }
    return n;
  }
}

// Only Flate metadata is decoded. Supply small chunks, bound total decoded
// output across the entire file, and cancel on the first limit violation.
async function metadata(d: Dict, input: Uint8Array, budget: Budget, width = 0): Promise<Uint8Array> {
  requirePdf(--budget.streams >= 0 && input.length <= 4 * MiB);
  const one = (v?: Value) => {
    if (!Array.isArray(v)) return v;
    requirePdf(v.length === 1);
    return v[0];
  };
  const filter = one(d.get("/Filter"));
  if (!filter) {
    requirePdf((budget.expanded -= input.length) >= 0);
    return input;
  }
  requirePdf(filter === "/FlateDecode" || filter === "/Fl");
  let pos = 0;
  const stream = new ReadableStream<BufferSource>({
    pull(controller) {
      if (pos === input.length) { controller.close(); return; }
      const next = Math.min(input.length, pos + 2048);
      controller.enqueue(new Uint8Array(input.subarray(pos, next)));
      pos = next;
    }
  });
  const reader = stream.pipeThrough(new DecompressionStream("deflate")).getReader();
  const chunks: Uint8Array[] = [];
  let size = 0;
  try {
    for (;;) {
      const { done, value } = await reader.read();
      if (done) break;
      requirePdf((budget.expanded -= value.length) >= 0 && chunks.length < 8192);
      size += value.length;
      chunks.push(value);
    }
  } finally { await reader.cancel().catch(() => {}); }
  const buf = new Uint8Array(size);
  pos = 0;
  for (const chunk of chunks) { buf.set(chunk, pos); pos += chunk.length; }
  const opts = one(d.get("/DecodeParms"));
  if (opts === undefined || opts === "null") return buf;
  const params = dict(opts), predictor = integer(params.get("/Predictor") ?? 1, 15);
  if (predictor === 1) return buf;
  // PNG row predictors used by Acrobat and other xref stream writers.
  requirePdf(width > 0 && predictor >= 10 && (params.get("/Columns") ?? 1) === width &&
    (params.get("/Colors") ?? 1) === 1 && (params.get("/BitsPerComponent") ?? 8) === 8 &&
    size % (width + 1) === 0);
  let out = 0;
  for (let i = 0; i < size;) {
    const kind = buf[i++];
    requirePdf(kind <= 4);
    for (let k = 0; k < width; k++) {
      const a = k ? buf[out - 1] : 0, b = out >= width ? buf[out - width] : 0;
      const c = k && out >= width ? buf[out - width - 1] : 0;
      const pa = Math.abs(b - c), pb = Math.abs(a - c), pc = Math.abs(a + b - 2*c);
      const delta = kind === 0 ? 0 : kind === 1 ? a : kind === 2 ? b : kind === 3 ?
        (a + b) >> 1 : pa <= pb && pa <= pc ? a : pb <= pc ? b : c;
      buf[out++] = buf[i++] + delta;
    }
  }
  return buf.subarray(0, out);
}

async function inspect(bytes: Uint8Array): Promise<boolean> {
  requirePdf(bytes instanceof Uint8Array && bytes.byteLength >= 40 && bytes.byteLength <= 10 * MiB);
  const budget: Budget = { tokens: 600000, scanned: 32*MiB, expanded: 8*MiB, streams: 256, rows: 50000 };
  // One code unit per byte keeps all PDF offsets valid, including binary streams.
  const decoder = new TextDecoder("windows-1252");
  const text = decoder.decode(bytes);
  requirePdf(text.length === bytes.length && /^%PDF-(?:1\.[0-7]|2\.0)[\x00\t\f ]*[\r\n]/.test(text));
  const end = text.lastIndexOf("startxref");
  requirePdf(end > 9);
  const trailer = /^startxref[\x00\t\n\f\r ]+(\d{1,16})[\x00\t\n\f\r ]+%%EOF[\x00\t\n\f\r ]*$/.exec(text.slice(end));
  requirePdf(trailer);
  const last = integer(Number(trailer[1]), end - 1);
  const rows = new Map<number, Row>();
  const revisions = new Set<number>();
  let root: Ref | undefined, encrypt: Value | undefined;
  function indirect(offset: number, expected?: Ref): Obj {
    requirePdf(offset >= 9 && offset < end && /\d/.test(text[offset]));
    const c = new Cursor(text, offset, budget);
    const id = c.uint(), gen = c.uint(65535);
    requirePdf(id > 0 && (!expected || id === expected.id && gen === expected.gen) && c.word() === "obj");
    const value = c.value(), next = c.word();
    if (next === "endobj") return {value, end: c.i};
    requirePdf(next === "stream");
    const length = integer(dict(value).get("/Length"), bytes.length);
    if (text[c.i] === "\r") c.i++;
    requirePdf(text[c.i++] === "\n");
    const payload = bytes.subarray(c.i, c.i + length);
    c.i += length;
    requirePdf(c.word() === "endstream" && c.word() === "endobj");
    return { value, payload, end: c.i };
  }
  async function section(offset: number, hybrid = false): Promise<Dict> {
    requirePdf(offset >= 9 && offset < end && revisions.size < 48 && !revisions.has(offset));
    revisions.add(offset);
    const local = new Map<number, Row>();
    function put(id: number, kind: number, a: number, b: number) {
      requirePdf(--budget.rows >= 0 && !local.has(id) && kind <= 2);
      if (kind === 1) requirePdf(id > 0 && a >= 9 && a < end && b <= 65535);
      if (kind === 2) requirePdf(id > 0 && a > 0 && b < 50000);
      local.set(id, {kind, a, b});
    }
    const c = new Cursor(text, offset, budget);
    let d: Dict;
    if (text.startsWith("xref", offset)) {
      requirePdf(!hybrid && c.word() === "xref");
      for (;;) {
        c.skip();
        if (text.startsWith("trailer", c.i)) { requirePdf(c.word() === "trailer"); break; }
        const first = c.uint(), count = c.uint(budget.rows);
        requirePdf(count > 0);
        for (let i = 0; i < count; i++) {
          const a = c.uint(10 * MiB);
          const b = c.uint(65535), kind = c.word();
          requirePdf(kind === "n" || kind === "f");
          put(first + i, kind === "n" ? 1 : 0, a, b);
        }
      }
      d = dict(c.value());
    } else {
      const obj = indirect(offset);
      d = dict(obj.value);
      requirePdf(d.get("/Type") === "/XRef" && obj.payload);
      const spec = d.get("/W");
      requirePdf(Array.isArray(spec) && spec.length === 3);
      const widths = spec.map(n => integer(n, 8));
      const width = widths[0] + widths[1] + widths[2];
      const ranges = d.get("/Index") ?? [0, d.get("/Size")];
      requirePdf(width > 0 && Array.isArray(ranges) && ranges.length % 2 === 0);
      const buf = await metadata(d, obj.payload, budget, width);
      let p = 0;
      function field(n: number) {
        let v = 0;
        requirePdf(p + n <= buf.length);
        while (n--) v = v*256 + buf[p++];
        return integer(v, 0xffffffff);
      }
      for (let k = 0; k < ranges.length; k += 2) {
        const first = integer(ranges[k]), count = integer(ranges[k+1], budget.rows);
        for (let j = 0; j < count; j++) put(first+j, widths[0] ? field(widths[0]) : 1, field(widths[1]), field(widths[2]));
      }
      requirePdf(p === buf.length);
      c.i = obj.end;
    }
    const size = integer(d.get("/Size"));
    requirePdf(local.size > 0 && size > 0);
    for (const [id, row] of local) {
      requirePdf(id < size);
      if (!rows.has(id) || hybrid && row.kind === 2 && rows.get(id)?.kind === 0) rows.set(id, row);
    }
    if (!root && d.has("/Root")) root = ref(d.get("/Root"));
    if (!encrypt) encrypt = d.get("/Encrypt");
    if (offset === last) {
      c.skip();
      // Linearized PDFs can point at a first-page section before their main table.
      requirePdf(c.i === end || (text.slice(0,1024).includes("/Linearized") && integer(d.get("/Prev")) > offset));
    }
    return d;
  }
  let offset = last;
  while (offset) {
    const d = await section(offset);
    if (d.has("/XRefStm")) await section(integer(d.get("/XRefStm"), end-1), true);
    offset = integer(d.get("/Prev") ?? 0, end - 1);
  }
  requirePdf(root);
  // A password-protected file cannot be fully inspected. Ask for an unlocked copy.
  requirePdf(!encrypt);
  const boundaries = new Set([end, ...revisions]);
  const startsOfObjects = new Set<number>();
  for (const [id, row] of rows) {
    if (row.kind === 1) {
      boundaries.add(row.a);
      startsOfObjects.add(row.a);
      const c = new Cursor(text, row.a, budget);
      requirePdf(/\d/.test(text[row.a]) && c.uint() === id && c.uint() === row.b && c.word() === "obj");
    } else if (row.kind === 2) requirePdf(rows.get(row.a)?.kind === 1);
  }
  // Check even objects outside the page tree. Restrict each search to the
  // next known boundary so a missing end marker cannot borrow a later one.
  const ordered = [...boundaries].sort((a,b) => a-b);
  for (let i = 0; i < ordered.length - 1; i++) {
    const at = ordered[i];
    if (startsOfObjects.has(at)) {
      const region = text.slice(at, ordered[i+1]);
      requirePdf(region.includes("endobj"));
    }
  }
  type Packed = { text: string; ids: number[]; starts: number[] };
  const packed = new Map<number, Packed>();
  function rowFor(r: Ref): Row {
    const row = rows.get(r.id);
    requirePdf(row && (row.kind === 1 && row.b === r.gen || row.kind === 2 && r.gen === 0));
    return row;
  }
  async function resolve(r: Ref): Promise<Value> {
    const row = rowFor(r);
    if (row.kind === 1) {
      const obj = indirect(row.a, r);
      requirePdf(!obj.payload);
      return obj.value;
    }
    requirePdf(!encrypt);
    let pack = packed.get(row.a);
    if (!pack) {
      const container = rowFor({id: row.a, gen: 0});
      requirePdf(container.kind === 1);
      const obj = indirect(container.a, {id: row.a, gen: 0});
      const d = dict(obj.value);
      requirePdf(obj.payload && d.get("/Type") === "/ObjStm");
      const n = integer(d.get("/N"), 50000), first = integer(d.get("/First"), 8 * MiB);
      const s = decoder.decode(await metadata(d, obj.payload, budget));
      requirePdf(n > 0 && first < s.length);
      const c = new Cursor(s, 0, budget), ids = [], starts = [];
      for (let i = 0; i < n; i++) {
        ids.push(c.uint());
        const start = first + c.uint(s.length);
        requirePdf(start < s.length && (!i || start > starts[i-1]));
        starts.push(start);
      }
      c.skip();
      requirePdf(c.i === first);
      starts.push(s.length);
      pack = {text:s, ids, starts};
      packed.set(row.a, pack);
    }
    requirePdf(pack.ids[row.b] === r.id);
    const c = new Cursor(pack.text, pack.starts[row.b], budget);
    const value = c.value();
    c.skip();
    requirePdf(c.i === pack.starts[row.b+1]);
    return value;
  }
  if (encrypt) {
    const enc = dict(encrypt instanceof Map ? encrypt : await resolve(ref(encrypt)));
    requirePdf(enc.has("/Filter"));
    if (enc.get("/Filter") === "/Standard") {
      requirePdf(enc.has("/R") && enc.get("/O") === "()" && enc.get("/U") === "()" && enc.has("/P"));
    }
  }
  const catalog = dict(await resolve(root));
  requirePdf(catalog.get("/Type") === "/Catalog");
  const seen = new Set<number>();
  async function visit(r: Ref, parent?: Ref, depth = 0): Promise<number> {
    requirePdf(depth < 48 && seen.size < 5000 && !seen.has(r.id));
    seen.add(r.id);
    const d = dict(await resolve(r));
    if (parent) {
      const p = ref(d.get("/Parent"));
      requirePdf(p.id === parent.id && p.gen === parent.gen);
      if (d.get("/Type") === "/Page") {
        const content = d.get("/Contents");
        if (content && content !== "null") {
          for (const entry of Array.isArray(content) ? content : [content]) rowFor(ref(entry));
        }
        return 1;
      }
    }
    requirePdf(d.get("/Type") === "/Pages");
    const value = d.get("/Kids");
    const kids = Array.isArray(value) ? value : await resolve(ref(value));
    requirePdf(Array.isArray(kids) && kids.length > 0 && kids.length <= 5000);
    let count = 0;
    for (const kid of kids) count += await visit(ref(kid), r, depth+1);
    requirePdf(count === d.get("/Count"));
    return count;
  }
  const pages = ref(catalog.get("/Pages")), pageRow = rowFor(pages);
  if (encrypt && pageRow.kind === 2) {
    // The stream index is public, but object contents are ciphertext. Verify
    // the envelope and index, never try to open a password-protected stream.
    const owner = rowFor({id: pageRow.a, gen: 0});
    requirePdf(owner.kind === 1);
    const obj = indirect(owner.a, {id:pageRow.a, gen:0}), d = dict(obj.value);
    return !!obj.payload?.length && d.get("/Type") === "/ObjStm" && pageRow.b < integer(d.get("/N"), 50000);
  }
  return (await visit(pages)) > 0;
}

export async function validatePdf(bytes: Uint8Array): Promise<boolean> {
  try { return await inspect(bytes); } catch { return false; }
}
