// Synthesize QorePay demo narration segments with Deepgram TTS (voice aura-asteria-en).
// Reads demo-narration.txt ([section] headers) and writes audio/<section>.mp3.
// Usage: node tts.mjs
import { readFileSync, writeFileSync, mkdirSync } from "node:fs";
import { execFileSync } from "node:child_process";

const KEY = readFileSync(`${process.env.HOME}/.config/deepgram/api-key`, "utf8").trim();
const text = readFileSync(new URL("./demo-narration.txt", import.meta.url), "utf8");
mkdirSync(new URL("./audio/", import.meta.url).pathname, { recursive: true });

const sections = [];
let cur = null;
for (const line of text.split("\n")) {
  const m = line.match(/^\[([a-z-]+)\]\s*$/);
  if (m) { cur = { name: m[1], lines: [] }; sections.push(cur); continue; }
  if (cur && line.trim() && !line.trim().startsWith("#")) cur.lines.push(line.trim());
}

for (const s of sections) {
  const body = s.lines.join(" ");
  const out = new URL(`./audio/${s.name}.mp3`, import.meta.url).pathname;
  const r = await fetch("https://api.deepgram.com/v1/speak?model=aura-asteria-en", {
    method: "POST",
    headers: { Authorization: `Token ${KEY}`, "Content-Type": "application/json" },
    body: JSON.stringify({ text: body }),
  });
  if (!r.ok) { console.error(`FAILED ${s.name}: HTTP ${r.status} ${await r.text()}`); process.exit(1); }
  writeFileSync(out, Buffer.from(await r.arrayBuffer()));
  const dur = parseFloat(execFileSync("ffprobe", ["-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", out], { encoding: "utf8" }).trim());
  console.log(`${s.name}: ${dur.toFixed(2)}s (${body.length} chars)`);
}
console.log("TTS done");
