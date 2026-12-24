// android/web/bridge.js for JavaScriptCore: bodies cross to Swift as bytes, not as base64 text.
import { Buffer } from "buffer/";
import { signRequest, syncServerTime } from "../../electron/crypto";

globalThis.Buffer = Buffer;
let edgeKey = null;
window.linerElectron = {
  signRequest: async (input) => signRequest(input),
  syncServerTime: async (value) => syncServerTime(value),
  setEdgeKey: (key) => { edgeKey = typeof key === "string" && /^[A-Za-z0-9_-]{16,128}$/.test(key) ? key : null; },
};
const EDGE_HOSTS = new Set(["api.tryliner.fun", "staging.tryliner.fun"]);
const pending = new Map();
let serial = 0;
window.networkResult = (id, error, status, url, headers, bytes) => pending.get(id)?.({ error, status, url, headers, bytes });

window.fetch = async (input, init) => {
  const request = new Request(input, init);
  const { url, method, signal } = request;
  const headers = Object.fromEntries(request.headers);
  if (edgeKey && EDGE_HOSTS.has(new URL(url).hostname) && !headers["x-liner-edge"]) headers["x-liner-edge"] = edgeKey;
  const body = method === "GET" || method === "HEAD" ? null : flat(await request.bytes());
  const id = ++serial;
  try {
    const result = await new Promise((resolve, reject) => {
      signal.throwIfAborted();
      signal.addEventListener("abort", () => { Native.cancel(id); reject(signal.reason); }, { once: true });
      pending.set(id, resolve);
      Native.request(id, url, method, headers, body);
    });
    if (result.error) throw new TypeError(result.error);
    const empty = result.status === 204 || result.status === 304 || method === "HEAD";
    const response = new Response(empty ? null : result.bytes, { status: result.status, headers: result.headers });
    response.url = result.url || url;
    return response;
  } finally { pending.delete(id); }
};
