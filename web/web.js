// The parts of the browser the engine needs, for JavaScriptCore inside the app: iOS lets the app's own
// code run while music plays with the screen locked, and puts a hidden web page to sleep.
// Host (Script.swift): log, timer, random, digest, hmac, decode, encode.
import "core-js/actual/url";
import "core-js/actual/url-search-params";
import "core-js/actual/structured-clone";
import "core-js/actual/atob";
import "core-js/actual/btoa";
import { ReadableStream, WritableStream, TransformStream } from "web-streams-polyfill";

const g = globalThis;
const say = (...a) => host.log(a.map((x) => (x instanceof Error ? `${x.name}: ${x.message}\n${x.stack}` : typeof x === "string" ? x : JSON.stringify(x))).join(" ").slice(0, 2000));
const quiet = () => {};
/** the host reads a view from the start of its buffer */
const flat = (b) => (b.byteOffset || b.byteLength !== b.buffer.byteLength ? b.slice() : b);
g.flat = flat;
const bytesOf = (v) => (v instanceof ArrayBuffer ? new Uint8Array(v) : new Uint8Array(v.buffer, v.byteOffset, v.byteLength));

class TextEncoder {
  encoding = "utf-8";
  encode(s = "") { return host.encode(String(s)); }
  encodeInto(s, target) {
    const b = this.encode(s), n = Math.min(b.length, target.length);
    target.set(b.subarray(0, n));
    return { read: s.length, written: n };
  }
}
class TextDecoder {
  #tail = null;
  constructor(label = "utf-8", { fatal = false, ignoreBOM = false } = {}) {
    if (!/^(utf-?8|unicode-1-1-utf-8)$/i.test(label)) throw new RangeError("encoding " + label);
    this.encoding = "utf-8"; this.fatal = fatal; this.ignoreBOM = ignoreBOM;
  }
  decode(input, { stream = false } = {}) {
    let b = input ? bytesOf(input) : new Uint8Array(0);
    if (this.#tail) {
      const all = new Uint8Array(this.#tail.length + b.length);
      all.set(this.#tail); all.set(b, this.#tail.length);
      b = all; this.#tail = null;
    }
    if (stream) {
      // a character cut in two by the end of the piece waits for the next one
      let i = b.length - 1, back = 0;
      while (i >= 0 && back < 3 && (b[i] & 0xc0) === 0x80) { i--; back++; }
      const need = i < 0 ? 0 : b[i] >= 0xf0 ? 4 : b[i] >= 0xe0 ? 3 : b[i] >= 0xc0 ? 2 : 1;
      if (i >= 0 && need > back + 1) { this.#tail = b.slice(i); b = b.subarray(0, i); }
    }
    if (!b.length) return "";
    const s = host.decode(flat(b));
    if (this.fatal && s.includes("\ufffd")) throw new TypeError("invalid utf-8");
    return !this.ignoreBOM && s.charCodeAt(0) === 0xfeff ? s.slice(1) : s;
  }
}

class DOMException extends Error {
  constructor(message = "", name = "Error") { super(message); Object.defineProperty(this, "name", { value: name }); }
  get code() { return { AbortError: 20, TimeoutError: 23, DataCloneError: 25 }[this.name] || 0; }
}
class Event {
  constructor(type, init = {}) { this.type = type; this.cancelable = !!init.cancelable; this.defaultPrevented = false; this.timeStamp = Date.now(); this.target = this.currentTarget = null; }
  preventDefault() { if (this.cancelable) this.defaultPrevented = true; }
  stopPropagation() {}
  stopImmediatePropagation() { this.stopped = true; }
}
class CustomEvent extends Event { constructor(type, init = {}) { super(type, init); this.detail = init.detail ?? null; } }
class EventTarget {
  #all = new Map();
  addEventListener(type, run, options) {
    if (!run) return;
    const o = typeof options === "object" && options ? options : {};
    if (o.signal?.aborted) return;
    const list = this.#all.get(type) || [];
    if (list.some((l) => l.run === run)) return;
    this.#all.set(type, [...list, { run, once: !!o.once }]);
    o.signal?.addEventListener("abort", () => this.removeEventListener(type, run), { once: true });
  }
  removeEventListener(type, run) { this.#all.set(type, (this.#all.get(type) || []).filter((l) => l.run !== run)); }
  dispatchEvent(e) {
    e.target = e.currentTarget = this;
    const call = (run) => { try { typeof run === "function" ? run.call(this, e) : run.handleEvent(e); } catch (x) { say("event", x); } };
    if (typeof this["on" + e.type] === "function") call(this["on" + e.type]);
    for (const l of this.#all.get(e.type) || []) {
      if (l.once) this.removeEventListener(e.type, l.run);
      call(l.run);
      if (e.stopped) break;
    }
    return !e.defaultPrevented;
  }
}

class AbortSignal extends EventTarget {
  aborted = false; reason = undefined; onabort = null;
  throwIfAborted() { if (this.aborted) throw this.reason; }
  static abort(reason) { const s = new AbortSignal(); stop(s, reason); return s; }
  static timeout(ms) { const s = new AbortSignal(); g.setTimeout(() => stop(s, new DOMException("The operation timed out.", "TimeoutError")), ms); return s; }
  static any(list) {
    const s = new AbortSignal();
    for (const one of list) {
      if (one.aborted) { stop(s, one.reason); break; }
      one.addEventListener("abort", () => stop(s, one.reason), { once: true });
    }
    return s;
  }
}
function stop(s, reason) {
  if (s.aborted) return;
  s.aborted = true;
  s.reason = reason === undefined ? new DOMException("The operation was aborted.", "AbortError") : reason;
  s.dispatchEvent(new Event("abort"));
}
class AbortController { signal = new AbortSignal(); abort(reason) { stop(this.signal, reason); } }

class Blob {
  #b;
  constructor(parts = [], { type = "" } = {}) {
    const all = [...parts].map((p) => (p instanceof Blob ? p.#b : p instanceof ArrayBuffer || ArrayBuffer.isView(p) ? bytesOf(p) : host.encode(String(p))));
    this.#b = all.length === 1 ? all[0].slice() : join(all);
    this.type = String(type).toLowerCase();
  }
  get size() { return this.#b.length; }
  slice(a = 0, b = this.size, type = "") { const x = new Blob([], { type }); x.#b = this.#b.subarray(a, b); return x; }
  async arrayBuffer() { return this.#b.slice().buffer; }
  async bytes() { return this.#b.slice(); }
  async text() { return new TextDecoder().decode(this.#b); }
  stream() { return streamOf(this.#b); }
}
class File extends Blob { constructor(parts, name, o = {}) { super(parts, o); this.name = name; this.lastModified = o.lastModified ?? Date.now(); } }
class FormData {
  #l = [];
  append(k, v) { this.#l.push([k, v]); }
  set(k, v) { this.delete(k); this.append(k, v); }
  get(k) { return this.#l.find((e) => e[0] === k)?.[1] ?? null; }
  has(k) { return this.#l.some((e) => e[0] === k); }
  delete(k) { this.#l = this.#l.filter((e) => e[0] !== k); }
  [Symbol.iterator]() { return this.#l[Symbol.iterator](); }
}

function join(list) {
  let n = 0;
  for (const b of list) n += b.length;
  const out = new Uint8Array(n);
  n = 0;
  for (const b of list) { out.set(b, n); n += b.length; }
  return out;
}
const streamOf = (bytes) => new ReadableStream({
  at: 0, type: undefined,
  pull(c) { const end = Math.min(this.at + 65536, bytes.length); if (end > this.at) c.enqueue(bytes.slice(this.at, end)); this.at = end; if (end >= bytes.length) c.close(); },
});

class Headers {
  #m = new Map();
  constructor(init) {
    if (!init) return;
    for (const [k, v] of typeof init[Symbol.iterator] === "function" ? init : Object.entries(init)) this.append(k, v);
  }
  append(k, v) { const n = String(k).toLowerCase(), was = this.#m.get(n); this.#m.set(n, was === undefined ? String(v).trim() : was + ", " + v); }
  set(k, v) { this.#m.set(String(k).toLowerCase(), String(v).trim()); }
  get(k) { return this.#m.get(String(k).toLowerCase()) ?? null; }
  has(k) { return this.#m.has(String(k).toLowerCase()); }
  delete(k) { this.#m.delete(String(k).toLowerCase()); }
  getSetCookie() { return []; }
  forEach(run, self) { for (const [k, v] of this) run.call(self, v, k, this); }
  entries() { return [...this.#m].sort((a, b) => (a[0] < b[0] ? -1 : 1))[Symbol.iterator](); }
  keys() { return [...this.entries()].map((e) => e[0])[Symbol.iterator](); }
  values() { return [...this.entries()].map((e) => e[1])[Symbol.iterator](); }
  [Symbol.iterator]() { return this.entries(); }
}

class Body {
  bodyUsed = false; _bytes = null; _stream = null;
  _fill(body, headers) {
    if (body === null || body === undefined) return;
    const kind = (t) => { if (t && !headers.has("content-type")) headers.set("content-type", t); };
    if (typeof body === "string") { this._bytes = host.encode(body); kind("text/plain;charset=UTF-8"); }
    else if (body instanceof ArrayBuffer || ArrayBuffer.isView(body)) this._bytes = bytesOf(body);
    else if (body instanceof Blob) { this._stream = body.stream(); kind(body.type); }
    else if (body instanceof g.URLSearchParams) { this._bytes = host.encode(body.toString()); kind("application/x-www-form-urlencoded;charset=UTF-8"); }
    else if (typeof body.getReader === "function") this._stream = body;
    else this._bytes = host.encode(String(body));
  }
  get body() {
    if (!this._stream && this._bytes) { this._stream = streamOf(this._bytes); this._bytes = null; }
    return this._stream;
  }
  async bytes() {
    if (this.bodyUsed) throw new TypeError("Body already used");
    this.bodyUsed = true;
    if (this._bytes) return this._bytes;
    if (!this._stream) return new Uint8Array(0);
    const reader = this._stream.getReader(), all = [];
    for (;;) { const { done, value } = await reader.read(); if (done) break; all.push(bytesOf(value)); }
    return join(all);
  }
  async arrayBuffer() { const b = await this.bytes(); return b.byteOffset === 0 && b.byteLength === b.buffer.byteLength ? b.buffer : b.slice().buffer; }
  async text() { return new TextDecoder().decode(await this.bytes()); }
  async json() { return JSON.parse(await this.text()); }
  async blob() { return new Blob([await this.bytes()], { type: this.headers.get("content-type") || "" }); }
  _copy(to) {
    if (this.bodyUsed) throw new TypeError("Body already used");
    if (this._bytes) to._bytes = this._bytes;
    else if (this._stream) [this._stream, to._stream] = this._stream.tee();
    return to;
  }
}
class Request extends Body {
  constructor(input, init = {}) {
    super();
    const from = input instanceof Request ? input : null;
    this.url = new g.URL(from ? from.url : String(input), g.location.href).href;
    this.method = String(init.method || from?.method || "GET").toUpperCase();
    this.headers = new Headers(init.headers || from?.headers);
    this.signal = init.signal || from?.signal || new AbortSignal();
    this.redirect = "follow"; this.credentials = "same-origin"; this.mode = "cors"; this.cache = "default";
    if (init.body !== undefined && init.body !== null) this._fill(init.body, this.headers);
    else if (from) from._copy(this);
  }
  clone() { return new Request(this); }
}
class Response extends Body {
  constructor(body = null, init = {}) {
    super();
    this.status = init.status ?? 200; this.statusText = init.statusText || "";
    this.headers = new Headers(init.headers); this.type = "default"; this.url = ""; this.redirected = false;
    this._fill(body, this.headers);
  }
  get ok() { return this.status >= 200 && this.status < 300; }
  clone() { const r = this._copy(new Response(null, this)); r.url = this.url; return r; }
  static json(v, init = {}) { return new Response(JSON.stringify(v), { ...init, headers: { "content-type": "application/json", ...init.headers } }); }
  static error() { return new Response(null, { status: 0 }); }
}

const timers = new Map();
let timerId = 0;
const timer = (every) => (run, ms = 0, ...args) => {
  const id = ++timerId;
  ms = Math.max(0, Number(ms) || 0);
  timers.set(id, () => { every ? host.timer(id, ms) : timers.delete(id); run(...args); });
  host.timer(id, ms);
  return id;
};
g.runTimer = (id) => { try { timers.get(id)?.(); } catch (e) { say("timer", e); } };

const algorithm = (a) => (typeof a === "string" ? a : a.name).toUpperCase();
const crypto = {
  getRandomValues(a) { bytesOf(a).set(host.random(a.byteLength)); return a; },
  randomUUID() {
    const b = host.random(16);
    b[6] = (b[6] & 15) | 64; b[8] = (b[8] & 63) | 128;
    const h = Array.from(b, (x) => x.toString(16).padStart(2, "0")).join("");
    return `${h.slice(0, 8)}-${h.slice(8, 12)}-${h.slice(12, 16)}-${h.slice(16, 20)}-${h.slice(20)}`;
  },
  subtle: {
    async digest(a, data) { return host.digest(algorithm(a), flat(bytesOf(data))).buffer; },
    async importKey(format, data, a) {
      if (format !== "raw" || algorithm(a) !== "HMAC") throw new DOMException("key", "NotSupportedError");
      return { hash: algorithm(a.hash), data: bytesOf(data).slice() };
    },
    async sign(a, key, data) { return host.hmac(key.hash, key.data, flat(bytesOf(data))).buffer; },
  },
};

const store = () => {
  const m = new Map();
  return { getItem: (k) => m.get(String(k)) ?? null, setItem: (k, v) => void m.set(String(k), String(v)), removeItem: (k) => void m.delete(String(k)), clear: () => m.clear(), key: (i) => [...m.keys()][i] ?? null, get length() { return m.size; } };
};
const page = new EventTarget();
const started = Date.now();
const put = (all) => { for (const [k, value] of Object.entries(all)) Object.defineProperty(g, k, { value, writable: true, configurable: true }); };
put({
  process: { env: { NODE_ENV: "production" } }, window: g, self: g, console: { log: quiet, info: quiet, debug: quiet, trace: quiet, group: quiet, groupEnd: quiet, warn: say, error: say },
  TextEncoder, TextDecoder, DOMException, Event, CustomEvent, EventTarget, AbortSignal, AbortController, Blob, File, FormData,
  Headers, Request, Response, ReadableStream, WritableStream, TransformStream, crypto,
  setTimeout: timer(false), setInterval: timer(true), clearTimeout: (id) => void timers.delete(id), clearInterval: (id) => void timers.delete(id),
  queueMicrotask: (run) => void Promise.resolve().then(run).catch((e) => say("microtask", e)),
  performance: { now: () => Date.now() - started, timeOrigin: started, mark: quiet, measure: quiet },
  location: new g.URL("https://engine.mefmajor.win/"), navigator: { userAgent: "MEF", language: "ru-RU", languages: ["ru-RU"], onLine: true, platform: "iPhone" },
  document: { cookie: "", visibilityState: "visible", hidden: false, addEventListener: quiet, removeEventListener: quiet },
  localStorage: store(), sessionStorage: store(),
  addEventListener: page.addEventListener.bind(page), removeEventListener: page.removeEventListener.bind(page), dispatchEvent: page.dispatchEvent.bind(page),
});

// a small store of files on the phone (apps older than 1.3 have none)
g.playerCache = {
  cache_dir: "",
  async get(key) { const b = host.load?.("player-" + key); return b?.length ? flat(b).buffer : undefined; },
  async set(key, value) { host.save?.("player-" + key, flat(bytesOf(value))); },
  async remove() {},
};
