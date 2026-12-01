// Render QorePay demo cards (HTML -> 1280x720 PNG) with headless Chromium.
// Usage: node render-cards.mjs  (reads demo/cards/*.html, writes demo/shots/*.png)
import { chromium } from "/home/hatch/workspace/rugrip/node_modules/playwright/index.mjs";
import { readdirSync, mkdirSync } from "node:fs";

const CARDS = new URL("./cards/", import.meta.url).pathname;
const OUT = new URL("./shots/", import.meta.url).pathname;
mkdirSync(OUT, { recursive: true });

const proxyUrl = process.env.HTTPS_PROXY || process.env.https_proxy || "";
let proxyOpt;
if (proxyUrl) {
  const u = new URL(proxyUrl);
  proxyOpt = { server: `${u.protocol}//${u.hostname}:${u.port}`, bypass: "127.0.0.1,localhost" };
  if (u.username) proxyOpt.username = decodeURIComponent(u.username);
  if (u.password) proxyOpt.password = decodeURIComponent(u.password);
}
const browser = await chromium.launch({ proxy: proxyOpt });
const page = await browser.newPage({ viewport: { width: 1280, height: 720 } });
for (const f of readdirSync(CARDS).filter((x) => x.endsWith(".html")).sort()) {
  await page.goto(`file://${CARDS}${f}`, { waitUntil: "load", timeout: 30000 });
  await page.waitForTimeout(400);
  const out = `${OUT}${f.replace(/\.html$/, ".png")}`;
  await page.screenshot({ path: out });
  console.log(`${f} -> ${out}`);
}
await browser.close();
console.log("cards done");
