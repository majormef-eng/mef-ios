// Runs the built engine in an empty context, like JavaScriptCore on the phone: node test.mjs search "queen"
import vm from "node:vm"; import fs from "node:fs"; import nodeCrypto from "node:crypto";
import os from "node:os";
const store = os.tmpdir() + "/mef-engine-"; const computer = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Safari/605.1.15";
const ctx = vm.createContext(Object.create(null));
const inner = (b) => { const u = vm.runInContext(`new Uint8Array(${b.length})`, ctx); u.set(b); return u; };
let calls = 0, searches = 0, refused = 0; const sizes = [];
ctx.host = {
  log: (s) => console.error("js:", s), timer: (id, ms) => setTimeout(() => ctx.runTimer(id), ms).unref?.() && 0,
  load: (k) => { try { return inner(fs.readFileSync(store + k)); } catch { return null; } }, save: (k, b) => fs.writeFileSync(store + k, b),
  random: (n) => inner(nodeCrypto.randomBytes(n)), encode: (s) => inner(Buffer.from(s, "utf8")), decode: (b) => Buffer.from(b.buffer, b.byteOffset, b.byteLength).toString("utf8"),
  digest: (a, b) => inner(nodeCrypto.createHash(a.replace("-", "")).update(b).digest()),
  hmac: (a, k, b) => inner(nodeCrypto.createHmac(a.replace("-", ""), k).update(b).digest()),
};
const ua = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Mobile/15E148 Safari/604.1";
const replies = new Map();
ctx.Native = {
  ready: () => console.error("ready"), authChanged() {}, importProgress: (s) => console.error("import", ((Date.now() - t) / 1000).toFixed(0), s), chunk: (k, d) => (sizes.push(d.length), true),
  cancel() {}, reply: (id, json) => replies.get(id)(JSON.parse(json)),
  async request(id, url, method, headers, body) {
    calls++;
    // NO=soundcloud: a place that does not answer at all
    if (process.env.NO && url.includes(process.env.NO)) return setTimeout(() => ctx.networkResult(id, "closed", 0, url, null, null), 20);
    // BLOCK=20: YouTube Music refuses every search after the 20th, as it does after a thousand
    if (process.env.BLOCK && /youtubei\/v1\/search/.test(url) && ++searches > Number(process.env.BLOCK)) { refused++; return setTimeout(() => ctx.networkResult(id, null, 403, url, vm.runInContext('({})', ctx), inner(Buffer.from('{}'))), 50); }
    try {
      const h = { "user-agent": /soundcloud|sndcdn/.test(new URL(url).host) ? computer : ua };
      for (const [k, v] of Object.entries(headers)) {
        if (["host", "cookie", "connection", "content-length", "accept-encoding", "origin", "referer"].includes(k)) continue;
        h[k === "x-liner-user-agent" ? "user-agent" : k] = v;
      }
      const host = new URL(url).hostname;
      if (/(youtube|googlevideo)\.com$/.test(host)) { h.origin = host === "www.youtube.com" ? "https://www.youtube.com" : "https://music.youtube.com"; h.referer = h.origin + "/"; }
      const r = await fetch(url, { method, headers: h, body: body ? Buffer.from(body) : undefined });
      const b = Buffer.from(await r.arrayBuffer());
      console.error(r.status, method, url.slice(0, 90), b.length);
      ctx.networkResult(id, null, r.status, r.url, vm.runInContext(`(${JSON.stringify(Object.fromEntries(r.headers))})`, ctx), inner(b));
    } catch (e) { console.error("net", url, e.message); ctx.networkResult(id, e.message, 0, url, null, null); }
  },
};
const t = Date.now();
vm.runInContext(fs.readFileSync(new URL("../Resources/engine/engine.js", import.meta.url), "utf8"), ctx, { filename: "engine.js" });
console.error("loaded in", Date.now() - t);
// @file: what is in the file
const [name, ...args] = process.argv.slice(2).map((a) => (a.startsWith("@") ? fs.readFileSync(a.slice(1), "utf8") : a));
const keep = setInterval(() => {}, 1000);
if (name) {
  const r = await new Promise((ok) => { replies.set(1, ok); ctx.engineCall(1, name, JSON.stringify(args.map((a) => (/^[{[]|^true$/.test(a) ? JSON.parse(a) : a)))); });
  console.log(JSON.stringify(r).slice(0, 1500), "\ntime", Date.now() - t, "requests", calls, "refused", refused, "chunks", sizes.length);
}
if (process.env.AGAIN) { await new Promise((r) => setTimeout(r, Number(process.env.AGAIN))); const b = Date.now(); const r = await new Promise((ok) => { replies.set(2, ok); ctx.engineCall(2, name, JSON.stringify(args.map((a) => (/^[{[]|^true$/.test(a) ? JSON.parse(a) : a)))); }); console.log("again", Date.now() - b, "ms", r.ok, r.data?.tracks?.length, "songs", r.data?.artists?.length, "artists"); }
clearInterval(keep); process.exit(0);
