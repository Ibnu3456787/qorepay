// Re-shoot the QorePay UI at exactly 1280x720 (viewport, not fullPage) for the demo video.
// Usage: serve the app first (npm run build && npx vite preview --port 4173), then: node reshoot-ui.mjs
import { chromium } from "/home/hatch/workspace/rugrip/node_modules/playwright/index.mjs";
import { mkdirSync } from "node:fs";

const BASE = "http://127.0.0.1:4173/";
const OUT = "/home/hatch/workspace/qorechain/qorepay/demo/shots";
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
const errors = [];
page.on("pageerror", (e) => errors.push(`pageerror: ${e.message}`));
page.on("console", (m) => { if (m.type() === "error") errors.push(`console: ${m.text()}`); });

await page.goto(BASE, { waitUntil: "networkidle", timeout: 60000 });
await page.waitForSelector("h1", { timeout: 30000 });
await page.waitForTimeout(6000); // let the invoice list load
await page.screenshot({ path: `${OUT}/ui-home.png` });
console.log("ui-home ok");

for (const [label, slug] of [["Disputes", "ui-disputes"], ["Agent & merchants", "ui-agent-merchants"]]) {
  await page.getByRole("button", { name: label }).click();
  await page.waitForTimeout(4000);
  await page.screenshot({ path: `${OUT}/${slug}.png` });
  console.log(`${slug} ok`);
}
console.log("JS errors:", errors.length ? errors : "none");
await browser.close();
