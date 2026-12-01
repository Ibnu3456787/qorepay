// pq-sign.mjs — sign a QorePay PQ-guard message with the guardian's ML-DSA-87 key.
// Usage: node pq-sign.mjs <invoiceId> <action> <amountWei>
//   action: release | rule | rule-appeal
// Prints the 0x-prefixed ML-DSA-87 signature (and the nonce + message hash).
// QoreChain diana testnet only. Guardian = deployer (QORE_DEPLOYER_MNEMONIC in .env).
import { readFileSync, existsSync } from "node:fs";
import { createPublicClient, http, defineChain } from "viem";
import { deriveUnifiedAccount, pqcSign } from "@qorechain/sdk";

const ENV_PATH = "/home/hatch/workspace/qorechain/qorepay/.env";
const ROOT = "/home/hatch/workspace/qorechain/qorepay";
const EVM_RPC = "https://evm-testnet.qore.host";

function loadEnv() {
  if (!existsSync(ENV_PATH)) throw new Error(`missing ${ENV_PATH}`);
  return Object.fromEntries(
    readFileSync(ENV_PATH, "utf8")
      .split("\n")
      .filter((l) => /^[A-Z0-9_]+=/.test(l))
      .map((l) => [l.slice(0, l.indexOf("=")), l.slice(l.indexOf("=") + 1).replace(/^"(.*)"$/, "$1")]),
  );
}

const [invoiceId, action, amountWei] = process.argv.slice(2);
if (!invoiceId || !action || !amountWei) {
  console.log("Usage: node pq-sign.mjs <invoiceId> <action: release|rule|rule-appeal> <amountWei>");
  process.exit(1);
}

const env = loadEnv();
const acc = await deriveUnifiedAccount(env.QORE_DEPLOYER_MNEMONIC, 0);
const deployments = JSON.parse(readFileSync(`${ROOT}/deployments.json`, "utf8"));
const QOREPAY = deployments.QorePay;
const ABI = JSON.parse(readFileSync(`${ROOT}/contracts/out/QorePay.sol/QorePay.json`, "utf8")).abi;

const chain = defineChain({ id: 9800, name: "qorechain-diana", nativeCurrency: { name: "QOR", symbol: "QOR", decimals: 18 }, rpcUrls: { default: { http: [EVM_RPC] } } });
const pub = createPublicClient({ chain, transport: http(EVM_RPC) });

const actionBytes32 = "0x" + Buffer.from(action, "utf8").toString("hex").padEnd(64, "0");
const nonce = await pub.readContract({ address: QOREPAY, abi: ABI, functionName: "pqNonce" });
const msg = await pub.readContract({
  address: QOREPAY,
  abi: ABI,
  functionName: "_pqMessage",
  args: [BigInt(invoiceId), actionBytes32, BigInt(amountWei), nonce],
});
const msgBytes = Buffer.from(msg.slice(2), "hex");
const sig = pqcSign(acc.pqc.secretKey, new Uint8Array(msgBytes));
console.log(`nonce: ${nonce}`);
console.log(`message: ${msg}`);
console.log(`signature: 0x${Buffer.from(sig).toString("hex")}`);
