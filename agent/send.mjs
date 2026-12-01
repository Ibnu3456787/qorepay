// send.mjs — one native QOR send from a .env role to a qor1 address (testnet only).
// Usage: node send.mjs <FROM_ROLE> <TO_QOR1> <AMOUNT_UQOR> [MEMO]
// Example: node send.mjs DEPLOYER qor1... 3000000
// Example: node send.mjs DEPLOYER qor1... 1 "bbqd-link:w8nC4xLx7nVE"
import { readFileSync, existsSync } from "node:fs";
import { StargateClient } from "@cosmjs/stargate";
import { EthNativeSigner, deriveUnifiedAccount } from "@qorechain/sdk";

const CHAIN_ID = "qorechain-diana";
const REST = "https://api-testnet.qore.host";
const RPC = "https://rpc-testnet.qore.host";
const ENV_PATH = "/home/hatch/workspace/qorechain/qorepay/.env";

const [role, to, amount, memo] = process.argv.slice(2);
if (!role || !to || !amount) {
  console.error("usage: node send.mjs <FROM_ROLE> <TO_QOR1> <AMOUNT_UQOR> [MEMO]");
  process.exit(1);
}
const env = Object.fromEntries(
  readFileSync(ENV_PATH, "utf8")
    .split("\n")
    .filter((l) => /^[A-Z0-9_]+=/.test(l))
    .map((l) => [l.slice(0, l.indexOf("=")), l.slice(l.indexOf("=") + 1).replace(/^"(.*)"$/, "$1")]),
);
const from = await deriveUnifiedAccount(env[`QORE_${role}_MNEMONIC`], 0);
const accRes = await fetch(`${REST}/cosmos/auth/v1beta1/accounts/${from.cosmos}`).then((r) => r.json());
const base = accRes.account?.base_account ?? accRes.account ?? {};
const signer = new EthNativeSigner(from, { signMode: "hybrid", rest: REST });
const transport = await StargateClient.connect(RPC);
const res = await signer.signAndBroadcast(transport, {
  chainId: CHAIN_ID,
  accountNumber: BigInt(base.account_number ?? 0),
  sequence: BigInt(base.sequence ?? 0),
  fee: { amount: [{ denom: "uqor", amount: "120000" }], gas: "800000" },
  memo: memo ?? "",
  messages: [{
    typeUrl: "/cosmos.bank.v1beta1.MsgSend",
    value: { fromAddress: from.cosmos, toAddress: to, amount: [{ denom: "uqor", amount }] },
  }],
});
console.log(res.code === 0 ? `sent ${Number(amount) / 1e6} QOR ${from.cosmos} -> ${to}: ${res.transactionHash}` : `REFUSED code ${res.code}: ${res.rawLog}`);
if (res.code) process.exitCode = 1;
transport.disconnect();
