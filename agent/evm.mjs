// evm.mjs — generic EVM write to any QorePay contract (testnet only).
// Opens a scoped EVM window for the role first (like agent.mjs ensureWindow).
// Usage: node evm.mjs <ROLE> <CONTRACT> <FUNCTION> [ARGS_JSON] [VALUE_WEI]
//   ROLE: DEPLOYER|GAS|MERCHANT|JUDGE1|JUDGE2|AGENT_SESSION
//   CONTRACT: QorePay|QoreUSD|QoreOracle|QoreStake|QoreSwap|QoreNFT|QoreMarket|QorePerps
//   ARGS_JSON: e.g. '["0x...", "800000000000000000", "1796250000", "0x676f..."]' (default [])
//   VALUE_WEI: integer wei to send (default 0)
// Prints: tx hash, receipt status, explorer link. Exits 1 on revert/failure.
import { readFileSync, existsSync } from "node:fs";
import { createPublicClient, createWalletClient, defineChain, http } from "viem";
import { privateKeyToAccount } from "viem/accounts";
import { StargateClient } from "@cosmjs/stargate";
import { EthNativeSigner, deriveUnifiedAccount, openEvmWindowMsg } from "@qorechain/sdk";
import { evmWindowStatus, evmWindowCost } from "@qorechain/evm";

const CHAIN_ID = "qorechain-diana";
const REST = "https://api-testnet.qore.host";
const RPC = "https://rpc-testnet.qore.host";
const EVM_RPC = "https://evm-testnet.qore.host";
const EXPLORER = "https://explore.qore.network/tx/";
const ROOT = "/home/hatch/workspace/qorechain/qorepay";
const ENV_PATH = `${ROOT}/.env`;
const DEPLOY_PATH = `${ROOT}/deployments.json`;

const diana = defineChain({ id: 9800, name: "QoreChain Testnet", nativeCurrency: { name: "QOR", symbol: "QOR", decimals: 18 }, rpcUrls: { default: { http: [EVM_RPC] } } });

const [role, contract, functionName, argsJson = "[]", valueStr = "0"] = process.argv.slice(2);
if (!role || !contract || !functionName) {
  console.error("usage: node evm.mjs <ROLE> <CONTRACT> <FUNCTION> [ARGS_JSON] [VALUE_WEI]");
  process.exit(1);
}
const env = Object.fromEntries(
  readFileSync(ENV_PATH, "utf8").split("\n").filter((l) => /^[A-Z0-9_]+=/.test(l))
    .map((l) => [l.slice(0, l.indexOf("=")), l.slice(l.indexOf("=") + 1).replace(/^"(.*)"$/, "$1")]),
);
const deployments = JSON.parse(readFileSync(DEPLOY_PATH, "utf8"));
const address = deployments[contract];
if (!address) throw new Error(`no ${contract} in deployments.json`);
const abi = JSON.parse(readFileSync(`${ROOT}/contracts/out/${contract}.sol/${contract}.json`, "utf8")).abi;

async function ensureWindow() {
  const acc = await deriveUnifiedAccount(env[`QORE_${role}_MNEMONIC`], 0);
  const w = await evmWindowStatus({ rest: REST, address: acc.cosmos });
  if (w.found && w.live && w.remainingTxs > 0) return;
  const perTx = evmWindowCost({ gas: 3_000_000n, maxFeePerGas: 250_000_000_000n });
  const msg = openEvmWindowMsg({ sender: acc.cosmos, blocks: 600n, maxTxs: 5n, maxValue: perTx * 5n });
  const res = await fetch(`${REST}/cosmos/auth/v1beta1/accounts/${acc.cosmos}`).then((r) => r.json());
  const base = res.account?.base_account ?? res.account ?? {};
  const signer = new EthNativeSigner(acc, { signMode: "hybrid", rest: REST });
  const transport = await StargateClient.connect(RPC);
  try {
    const r = await signer.signAndBroadcast(transport, {
      chainId: CHAIN_ID, accountNumber: BigInt(base.account_number ?? 0), sequence: BigInt(base.sequence ?? 0),
      fee: { amount: [{ denom: "uqor", amount: "100000" }], gas: "800000" }, messages: [msg],
    });
    if (r.code) throw new Error(`window open refused code ${r.code}: ${r.rawLog}`);
    console.log(`  (opened EVM window for ${role}: ${r.transactionHash})`);
    await new Promise((s) => setTimeout(s, 10000));
  } finally { transport.disconnect(); }
}

function parseArg(a) {
  if (typeof a === "string" && /^\d+$/.test(a) && a.length > 15) return BigInt(a);
  return a;
}
const args = JSON.parse(argsJson).map(parseArg);
const pub = createPublicClient({ chain: diana, transport: http() });
const account = privateKeyToAccount(env[`QORE_${role}_PRIVATE_KEY`]);
const wallet = createWalletClient({ account, chain: diana, transport: http() });

await ensureWindow();
try {
  const hash = await wallet.writeContract({ address, abi, functionName, args, value: BigInt(valueStr) });
  const receipt = await pub.waitForTransactionReceipt({ hash });
  console.log(`${contract}.${functionName}: ${receipt.status}  tx ${hash}`);
  console.log(`  ${EXPLORER}${hash}`);
  if (receipt.status !== "success") process.exitCode = 1;
} catch (e) {
  console.log(`${contract}.${functionName}: FAILED: ${String(e?.message ?? e).slice(0, 500)}`);
  process.exitCode = 1;
}
