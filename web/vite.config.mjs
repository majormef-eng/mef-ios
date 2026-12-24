// The js engine for the iPhone app: the same code as on Android, in one file, with the browser parts
// JavaScriptCore lacks, and AAC instead of Opus, which iOS cannot play. From the project root:
//   (cd ios/web && npm install) && node node_modules/vite/bin/vite.js build --config ios/web/vite.config.mjs
import base from "../../android/web/vite.config.mjs";
const aac = {
  name: "mef-ios", enforce: "pre",
  resolveId(id, from) {
    if (id === "./bridge" && from?.replaceAll("\\", "/").endsWith("/android/web/engine.js")) return import.meta.dirname + "/bridge.js";
  },
  transform(code, id) {
    if (!id.replaceAll("\\", "/").endsWith("/features/player/engine/streamResolver.ts")) return;
    const from = "resolveDirectAudioStream(videoId, { signal })";
    if (!code.includes(from)) this.error("streamResolver changed: AAC is not requested any more");
    return code.replace(from, 'resolveDirectAudioStream(videoId, { signal, preferredCodec: "aac" })');
  },
};
export default {
  ...base, root: import.meta.dirname, plugins: [aac],
  define: { ...base.define, "process.env.NODE_ENV": '"production"' },
  build: {
    lib: { entry: import.meta.dirname + "/engine.js", formats: ["iife"], name: "mef", fileName: () => "engine.js" },
    target: "safari17", outDir: import.meta.dirname + "/../Resources/engine", emptyOutDir: true,
  },
};
