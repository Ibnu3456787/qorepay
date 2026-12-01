// distribute.mjs — send test QOR from the deployer to the other QorePay accounts.
// QoreChain diana testnet only. Reads mnemonics from ~/workspace/qorechain/qorepay/.env (0600).
// Usage: node distribute.mjs   (amounts hardcoded: 5 QOR each to GAS, MERCHANT, JUDGE1, JUDGE2)
import { readFileSync, existsSync } from "node:fs";
import { StargateClient } from "@cosmjs/stargate";
import { EthNativeSigner, deriveUnifiedAccount } from "@qorechain/sdk";

const CHAIN_ID = "qorechain-diana";
const REST = "https://api-testnet.qore.host";
const RPC = "https://rpc-testnet.qore.host";
const ENV_PATH = "/home/hatch/workspace/qorechain/qorepay/.env";

const SENDS = [
  ["GAS", "5000000"],
  ["MERCHANT", "5000000"],
  ["JUDGE1", "5000000"],
  ["JUDGE2", "5000000"],
];

function loadEnv() {
  if (!existsSync(ENV_PATH)) throw new Error(`missing ${ENV_PATH}`);
  return Object.fromEntries(
    readFileSync(ENV_PATH, "utf8")
      .split("\n")
      .filter((l) => /^[A-Z0-9_]+=/.test(l))
      .map((l) => [l.slice(0, l.indexOf("=")), l.slice(l.indexOf("=") + 1).replace(/^"(.*)"$/, "$1")]),
  );
}

async function accountSequence(rest, address) {
  const res = await fetch(`${rest}/cosmos/auth/v1beta1/accounts/${address}`);
  if (!res.ok) throw new Error(`account query failed: HTTP ${res.status}`);
  const body = await res.json();
  const acc = body.account?.base_account ?? body.account ?? {};
  return { accountNumber: BigInt(acc.account_number ?? "0"), sequence: BigInt(acc.sequence ?? "0") };
}

const env = loadEnv();
const deployer = await deriveUnifiedAccount(env.QORE_DEPLOYER_MNEMONIC, 0);
const signer = new EthNativeSigner(deployer, { signMode: "hybrid", rest: REST });
const transport = await StargateClient.connect(RPC);

for (const [role, amount] of SENDS) {
  const to = env[`QORE_${role}_COSMOS`];
  const { accountNumber, sequence } = await accountSequence(REST, deployer.cosmos);
  const msg = {
    typeUrl: "/cosmos.bank.v1beta1.MsgSend",
    value: { fromAddress: deployer.cosmos, toAddress: to, amount: [{ denom: "uqor", amount }] },
  };
  const fee = { amount: [{ denom: "uqor", amount: "120000" }], gas: "800000" };
  const res = await signer.signAndBroadcast(transport, {
    chainId: CHAIN_ID, accountNumber, sequence, fee, messages: [msg],
  });
  console.log(`${role} ${to}: ${Number(amount) / 1e6} QOR -> ${res.code === 0 ? res.transactionHash : `REFUSED code ${res.code}: ${res.rawLog}`}`);
  if (res.code) process.exitCode = 1;
}
transport.disconnect();
