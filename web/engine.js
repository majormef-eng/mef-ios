import "./web.js";
import "../../android/web/engine.js";
import { getWebPlayer } from "@/shared/youtube/innertube/webRemixAudio";
import { resolveDirectAudioStream } from "@/shared/youtube";
import { soundcloud, rememberSoundCloudClientId } from "@/shared/media/soundcloud";

// Everything slow that does not need a track is done while the app opens: YouTube's player is read
// and SoundCloud's key is found, so the first song only asks for itself.
const text = (b) => (b?.length ? new TextDecoder().decode(b) : "");
const known = text(host.load?.("soundcloud-client"));
if (known) rememberSoundCloudClientId(known);
const call = window.engineCall;
window.engineCall = async (id, name, args) => {
  if (name !== "warm") return call(id, name, args);
  const signal = AbortSignal.timeout(30000), t = Date.now(), took = {};
  const step = async (key, run) => { try { await run(); took[key] = Date.now() - t; } catch (e) { took[key] = String(e?.message || e).slice(0, 80); } };
  await Promise.all([
    // one long song on trial: a session that YouTube limits to the first minute is changed before the music
    step("youtube", async () => { await getWebPlayer(); await resolveDirectAudioStream("kJQP7kiw5Fk", { signal, preferredCodec: "aac" }); }),
    step("soundcloud", async () => {
      const client = await soundcloud.api.clientId.get(undefined, signal);
      if (client && client !== known) host.save?.("soundcloud-client", new TextEncoder().encode(client));
    }),
  ]);
  Native.reply(id, JSON.stringify({ ok: true, data: took }));
};
