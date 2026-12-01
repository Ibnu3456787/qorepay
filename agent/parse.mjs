// parse.mjs — deterministic natural-language instruction parser for the QorePay agent.
// No external LLM: plain patterns, so the demo cannot fail on a model call.
// Amounts are in QOR (human units); the agent converts to wei (1 QOR = 1e18).
//
// Supported:
//   pay invoice #12 | pay invoice 12 | pay #12
//   pay invoices #12 and #13 | pay #12, #13, #14
//   pay all invoices | pay all pending invoices
//   pay all invoices under 2 QOR | pay all invoices from merchant 0x... under 2 QOR
//   swap 2 QOR to qUSD | swap 2 QOR for qUSD
//   stake 1 QOR
//   open long 0.5 QOR 10x | open short 1 QOR 20x
//   close position #3
//   revoke agent | show rules | status

const QOR_RE = "(\\d+(?:\\.\\d{1,6})?)\\s*qor"; // text is lowercased before matching
const ADDR_RE = "0x[0-9a-fA-F]{40}";

export function parseInstruction(raw) {
  const text = String(raw ?? "").trim().toLowerCase().replace(/[,;]+/g, " ");
  if (!text) return { action: "unknown", reason: "empty instruction" };

  // revoke / status
  if (/revoke(\s+the)?\s+agent/.test(text)) return { action: "revoke" };
  if (/^(show|what are|check)(\s+the)?\s+(rules|limits|status)/.test(text) || text === "status" || text === "rules") {
    return { action: "status" };
  }

  // close a perps position
  let m = text.match(/close\s+position\s*#?(\d+)/);
  if (m) return { action: "perp-close", positionId: Number(m[1]) };

  // open a perps position
  m = text.match(new RegExp(`open\\s+(long|short)\\s+${QOR_RE}(?:\\s+at)?\\s+(\\d+)x`));
  if (m) return { action: "perp-open", side: m[1], marginQor: m[2], leverage: Number(m[3]) };
  m = text.match(new RegExp(`open\\s+(long|short)\\s+${QOR_RE}`));
  if (m) return { action: "perp-open", side: m[1], marginQor: m[2], leverage: 1 };

  // swap
  m = text.match(new RegExp(`swap\\s+${QOR_RE}\\s+(?:to|for)\\s+(qusd|qor)`));
  if (m) return { action: "swap", amountQor: m[1], to: m[2].toUpperCase() };

  // stake
  m = text.match(new RegExp(`stake\\s+${QOR_RE}`));
  if (m) return { action: "stake", amountQor: m[1] };

  // pay-all with filters
  if (/pay\s+all(\s+pending)?\s+invoices/.test(text)) {
    const out = { action: "pay-all" };
    const max = text.match(new RegExp(`under\\s+${QOR_RE}`));
    if (max) out.maxQor = max[1];
    const merch = text.match(new RegExp(`from\\s+merchant\\s+(${ADDR_RE}|[a-z0-9][a-z0-9 _-]{2,40})`));
    if (merch) out.merchant = merch[1].trim();
    return out;
  }

  // pay specific invoices: collect every #N / invoice N
  if (/pay\b/.test(text)) {
    const ids = [...text.matchAll(/#(\d+)|invoice\s+(\d+)/g)].map((x) => Number(x[1] ?? x[2]));
    if (ids.length > 0) return { action: "pay", invoiceIds: [...new Set(ids)] };
  }

  return { action: "unknown", reason: `could not parse: "${raw}"` };
}

// Self-test: node parse.mjs
if (import.meta.url === `file://${process.argv[1]}`) {
  const cases = [
    "pay invoice #12",
    "pay invoices #12 and #13",
    "pay all invoices",
    "pay all invoices from merchant 0x29E9C20743040a00bFd423296cdffB0Bc72487B1 under 2 QOR",
    "pay all pending invoices under 1 QOR",
    "swap 2 QOR to qUSD",
    "stake 1 QOR",
    "open long 0.5 QOR 10x",
    "open short 1 QOR",
    "close position #3",
    "revoke agent",
    "show rules",
    "do something weird",
  ];
  for (const c of cases) console.log(JSON.stringify(c), "=>", JSON.stringify(parseInstruction(c)));
}
