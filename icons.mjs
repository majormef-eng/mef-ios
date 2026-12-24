// Draws the icons to choose from (BrandMark in Festive.swift is the same picture): node icons.mjs, needs ffmpeg.
import fs from "node:fs"; import { execFileSync } from "node:child_process";
const rgb = (h) => [16, 8, 0].map((s) => (h >> s) & 255);
const mix = (a, b, t) => "#" + rgb(a).map((v, i) => Math.round(v + (rgb(b)[i] - v) * t).toString(16).padStart(2, "0")).join("");
const canvas = 0x150e1a, colors = { pink: 0xff9ecf, red: 0xff7b7b, orange: 0xffb36b, yellow: 0xffe07a, lime: 0xdcf4ca, green: 0x8befa6, teal: 0x7fe3dd, sky: 0x8ccbff, blue: 0x8e9bff, violet: 0xc6a2ff };
const icons = { santa: ["#fff4f4", ["#d92b45", "#8e1231", "#4a0a1e"]], ice: ["#c7f7ff", ["#2b6c8f", "#123a57", "#0a1d33"]], pine: ["#ffe3a1", ["#1f6a4a", "#0e3b2b", "#071f18"]] };
for (const [k, c] of Object.entries(colors)) {
  if (k !== "pink") icons[k] = [mix(c, 0, 0), [mix(c, canvas, 0.72), "#1b1122", mix(canvas, 0, 0)]];
  icons[k + "-solid"] = [mix(canvas, 0, 0), [mix(c, 0xffffff, 0.3), mix(c, 0, 0), mix(c, 0, 0.25)]];
}
/** distance to the letter in its own units, negative inside: legs, two arches, the head of the note */
function letter(x, y) {
  const leg = (cx, to) => Math.hypot(x - cx, Math.max(0, 12.8 - y, y - to)) - 2.3;
  const arch = (cx) => (y > 12.8 ? 99 : Math.abs(Math.hypot(x - cx, y - 12.8) - 6.4) - 2.3);
  const a = (24 * Math.PI) / 180, dx = x - 26.03, dy = y - 28.8, u = dx * Math.cos(a) - dy * Math.sin(a), v = dx * Math.sin(a) + dy * Math.cos(a);
  const k = Math.hypot(u / 5.6, v / 4), head = k === 0 ? -4 : ((k - 1) * k) / Math.hypot(u / 31.36, v / 16);
  return Math.min(leg(3.5, 28.5), leg(16.3, 28.5), leg(29.1, 27.7), arch(9.9), arch(22.7), head);
}
function draw(ink, back) {
  const hex = (c) => rgb(parseInt(c.slice(1), 16)), i = hex(ink), b = back.map(hex), out = Buffer.alloc(1024 * 1024 * 3);
  for (let y = 0, o = 0; y < 1024; y++) for (let x = 0; x < 1024; x++) {
    const t = Math.min(1, Math.hypot(x - 665, y - 287) / 1024) * 2, n = Math.min(1, Math.floor(t)), f = t - n;
    const on = Math.min(1, Math.max(0, 0.5 - letter((x + 0.5 - 240.6) / 16.4, (y + 0.5 - 223) / 16.4) * 16.4)), noise = Math.random() - 0.5;
    for (let c = 0; c < 3; c++) { const g = b[n][c] + (b[n + 1][c] - b[n][c]) * f + noise; out[o++] = Math.max(0, Math.min(255, Math.round(g + (i[c] - g) * on))); }
  }
  return out;
}
for (const [name, [ink, back]] of Object.entries(icons)) {
  const dir = `Resources/Assets.xcassets/${name}.appiconset`;
  fs.mkdirSync(dir, { recursive: true });
  execFileSync("ffmpeg", ["-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", "1024x1024", "-i", "-", dir + "/icon.png"], { input: draw(ink, back) });
  fs.writeFileSync(dir + "/Contents.json", JSON.stringify({ images: [{ filename: "icon.png", idiom: "universal", platform: "ios", size: "1024x1024" }], info: { author: "xcode", version: 1 } }));
}
