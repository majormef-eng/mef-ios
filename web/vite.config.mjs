// The js engine for the iPhone app: the same code as on Android, in one file, with the browser parts
// JavaScriptCore lacks, and AAC instead of Opus, which iOS cannot play. From the project root:
//   (cd ios/web && npm install) && node node_modules/vite/bin/vite.js build --config ios/web/vite.config.mjs
import fs from "node:fs";
import base from "../../android/web/vite.config.mjs";
const aac = {
  name: "mef-ios", enforce: "pre",
  resolveId(id, from) {
    if (id === "./bridge" && from?.replaceAll("\\", "/").endsWith("/android/web/engine.js")) return import.meta.dirname + "/bridge.js";
  },
  // the phone takes the engine with the higher number: its own or the one from the server
  closeBundle() { fs.writeFileSync(import.meta.dirname + "/../Resources/engine/build.txt", String(Math.floor(Date.now() / 1000))); },
  transform(code, id) {
    // the phone has its own interface: the desktop's translations only slow the start down
    if (/\/languages\/locales\/(?!en\.json)[\w-]+\.json$/.test(id.replaceAll("\\", "/"))) return { code: "export default {}", moduleType: "js" };
    // YouTube's player, once read, stays on the phone until YouTube changes it
    if (id.replaceAll("\\", "/").endsWith("/youtube/innertube/webRemixAudio.ts")) {
      const from = "retrieve_player: true,";
      if (!code.includes(from)) this.error("webRemixAudio changed: the player is not kept any more");
      return code.replace(from, from + " cache: globalThis.playerCache,");
    }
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
    // libraries of the desktop's interface that nothing here calls
    rolldownOptions: { treeshake: { moduleSideEffects: (id) => !/[\\/](motion-dom|motion-utils|framer-motion|tailwind-merge|react|scheduler|lucide-react)[\\/]/.test(id) } },
    target: "safari17", outDir: import.meta.dirname + "/../Resources/engine", emptyOutDir: true,
  },
};
