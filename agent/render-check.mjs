// render-check.mjs — headless-render the QorePay UI, verify it mounts with the
// deployed address, and screenshot each tab for evidence / the demo video.
import { chromium } from "/home/hatch/workspace/rugrip/node_modules/playwright/index.mjs";
import { writeFileSync } from "node:fs";

const BASE = "http://127.0.0.1:4173/";
const OUT = "/home/hatch/workspace/qorechain/qorepay/demo-shots";
const { mkdirSync } = await import("node:fs");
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
const page = await browser.newPage({ viewport: { width: 1280, height: 800 } });
const errors = [];
page.on("pageerror", (e) => errors.push(`pageerror: ${e.message}`));
page.on("console", (m) => { if (m.type() === "error") errors.push(`console: ${m.text()}`); });

await page.goto(BASE, { waitUntil: "networkidle", timeout: 60000 });
await page.waitForSelector("h1", { timeout: 30000 });
const bodyText = await page.evaluate(() => document.body.innerText);
console.log("H1:", await page.evaluate(() => document.querySelector("h1")?.textContent));
console.log("shows deployed address:", bodyText.includes("0x3C9d8E79464e83C84AbFF84666E76ACf02B020bE"));
console.log("shows 'not deployed yet':", bodyText.includes("not deployed yet"));
console.log("mentions testnet/9800:", bodyText.includes("9800") || bodyText.includes("testnet"));
await page.screenshot({ path: `${OUT}/ui-home.png`, fullPage: true });

// Tabs are buttons; click each and screenshot.
for (const label of ["Disputes", "Agent & merchants"]) {
  await page.getByRole("button", { name: label }).click();
  await page.waitForTimeout(2500);
  const slug = label.toLowerCase().replace(/[^a-z]+/g, "-");
  await page.screenshot({ path: `${OUT}/ui-${slug}.png`, fullPage: true });
  console.log(`tab ${label}:`, (await page.evaluate(() => document.body.innerText)).slice(0, 200).replace(/\n/g, " | "));
}
console.log("JS errors:", errors.length ? errors : "none");
await browser.close();
