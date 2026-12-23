// The js engine for the iPhone app: the same code as on Android, in one file, and AAC instead of
// Opus, which iOS cannot play. Run from the project root:
//   node node_modules/vite/bin/vite.js build --config ios/web/vite.config.mjs
import base from "../../android/web/vite.config.mjs";
const aac = {
  name: "mef-aac", enforce: "pre",
  transform(code, id) {
    if (!id.replaceAll("\\", "/").endsWith("/features/player/engine/streamResolver.ts")) return;
    const from = "resolveDirectAudioStream(videoId, { signal })";
    if (!code.includes(from)) this.error("streamResolver changed: AAC is not requested any more");
    return code.replace(from, 'resolveDirectAudioStream(videoId, { signal, preferredCodec: "aac" })');
  },
};
export default {
  ...base, plugins: [aac],
  build: {
    lib: { entry: base.root + "/engine.js", formats: ["es"], fileName: () => "engine.js" },
    target: "safari17", outDir: import.meta.dirname + "/../Resources/engine", emptyOutDir: true,
  },
};
