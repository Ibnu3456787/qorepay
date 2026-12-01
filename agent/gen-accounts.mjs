// gen-accounts.mjs — QorePay throwaway TESTNET accounts (diana only).
// Writes mnemonics/keys to ~/workspace/qorechain/qorepay/.env (mode 600).
// Prints ONLY addresses. Run once.
import { writeFileSync, chmodSync } from "node:fs";
import { randomBytes } from "node:crypto";
import { generateMnemonic, deriveUnifiedAccount } from "@qorechain/sdk";

const ENV_PATH = "/home/hatch/workspace/qorechain/qorepay/.env";
const roles = ["DEPLOYER", "GAS", "MERCHANT", "JUDGE1", "JUDGE2", "AGENT_SESSION"];
const lines = ["# QorePay testnet-only throwaway accounts (qorechain-diana). NEVER commit. NEVER fund on mainnet."];
const addrs = {};
for (const role of roles) {
  const m = generateMnemonic(256);
  const acc = await deriveUnifiedAccount(m, 0);
  lines.push(`QORE_${role}_MNEMONIC="${m}"`);
  lines.push(`QORE_${role}_PRIVATE_KEY=${acc.privateKey}`);
  lines.push(`QORE_${role}_EVM=${acc.evm}`);
  lines.push(`QORE_${role}_COSMOS=${acc.cosmos}`);
  addrs[role] = { evm: acc.evm, cosmos: acc.cosmos };
}
// Agent ed25519 key (native lane, workshop-2 pattern)
const ed = randomBytes(32).toString("hex");
lines.push(`AGENT_ED25519_KEY=${ed}`);
writeFileSync(ENV_PATH, lines.join("\n") + "\n", { mode: 0o600 });
chmodSync(ENV_PATH, 0o600);
console.log(JSON.stringify(addrs, null, 2));
console.log("AGENT_ED25519_KEY=generated (in .env, not printed)");
console.log(`wrote ${ENV_PATH} (0600)`);
