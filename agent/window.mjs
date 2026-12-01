// window.mjs — PQ-key registration + EVM authorisation windows for QorePay.
// QoreChain diana testnet only. Fresh code using the published @qorechain/sdk.
//
//   node window.mjs status [ROLE]     account, PQC key, live window
//   node window.mjs register [ROLE]   register the ML-DSA-87 key (once, classical)
//   node window.mjs open [ROLE]       open a scoped EVM window (600 blocks, N txs)
// Roles come from ~/workspace/qorechain/qorepay/.env (QORE_<ROLE>_MNEMONIC).
import { readFileSync, existsSync } from "node:fs";
import { StargateClient } from "@cosmjs/stargate";
import {
  EthNativeSigner,
  deriveUnifiedAccount,
  buildRegisterPqcKeyMsg,
  signProofOfPossession,
  fetchPqcStatus,
  isRegisteredPqcKey,
  openEvmWindowMsg,
} from "@qorechain/sdk";
import { evmWindowCost, evmWindowStatus } from "@qorechain/evm";

const CHAIN_ID = "qorechain-diana";
const REST = process.env.QORE_REST_URL?.trim() || "https://api-testnet.qore.host";
const RPC = process.env.QORE_RPC_URL?.trim() || "https://rpc-testnet.qore.host";
const ENV_PATH = "/home/hatch/workspace/qorechain/qorepay/.env";

function loadEnv() {
  if (!existsSync(ENV_PATH)) throw new Error(`missing ${ENV_PATH}`);
  return Object.fromEntries(
    readFileSync(ENV_PATH, "utf8")
      .split("\n")
      .filter((l) => /^[A-Z0-9_]+=/.test(l))
      .map((l) => [l.slice(0, l.indexOf("=")), l.slice(l.indexOf("=") + 1).replace(/^"(.*)"$/, "$1")]),
  );
}

async function account(role) {
  const env = loadEnv();
  const m = env[`QORE_${role}_MNEMONIC`];
  if (!m) throw new Error(`no QORE_${role}_MNEMONIC in .env`);
  return deriveUnifiedAccount(m, 0);
}

async function accountSequence(rest, address) {
  const res = await fetch(`${rest}/cosmos/auth/v1beta1/accounts/${address}`);
  if (res.status === 404) throw new Error(`${address} does not exist on chain yet: send it some QOR first (faucet)`);
  if (!res.ok) throw new Error(`account query failed: HTTP ${res.status}`);
  const body = await res.json();
  const acc = body.account?.base_account ?? body.account ?? {};
  return { accountNumber: BigInt(acc.account_number ?? "0"), sequence: BigInt(acc.sequence ?? "0") };
}

const FEE = { amount: [{ denom: "uqor", amount: "100000" }], gas: "800000" };

async function broadcast(acc, mode, messages) {
  const { accountNumber, sequence } = await accountSequence(REST, acc.cosmos);
  const signer = new EthNativeSigner(acc, { signMode: mode, rest: REST });
  const transport = await StargateClient.connect(RPC);
  try {
    return await signer.signAndBroadcast(transport, { chainId: CHAIN_ID, accountNumber, sequence, fee: FEE, messages });
  } finally {
    transport.disconnect();
  }
}

const cmds = {
  async status(role = "DEPLOYER") {
    const acc = await account(role);
    console.log(`account:  ${acc.evm}  (${acc.cosmos})`);
    const pqc = await fetchPqcStatus({ rest: REST, address: acc.cosmos });
    const mine = pqc.registered ? isRegisteredPqcKey(pqc, acc.pqc.publicKey) : false;
    console.log(`PQC key:  ${pqc.registered ? (mine === false ? "registered, but NOT this key" : "registered") : "not registered (run: node window.mjs register)"}`);
    const w = await evmWindowStatus({ rest: REST, address: acc.cosmos });
    if (!w.found) console.log("window:   none (run: node window.mjs open)");
    else console.log(`window:   ${w.live ? "live" : "not usable"}; ${w.remainingBlocks} blocks, ${w.remainingTxs} txs, ${w.remainingValue} uqor left`);
  },
  async register(role = "DEPLOYER") {
    const acc = await account(role);
    const pqc = await fetchPqcStatus({ rest: REST, address: acc.cosmos });
    if (pqc.registered) {
      console.log(`${acc.cosmos}: ML-DSA-87 key already registered`);
      return;
    }
    const pop = signProofOfPossession({ chainId: CHAIN_ID, account: acc.cosmos, keypair: acc.pqc });
    const msg = buildRegisterPqcKeyMsg(acc.cosmos, { pqcKeypair: acc.pqc, proofOfPossession: pop });
    const res = await broadcast(acc, "classical", [msg]);
    console.log(res.code === 0 ? `registered: ${res.transactionHash}` : `REFUSED code ${res.code}: ${res.rawLog}`);
    if (res.code) process.exitCode = 1;
  },
  async open(role = "DEPLOYER") {
    const acc = await account(role);
    const blocks = BigInt(process.env.QORE_WINDOW_BLOCKS ?? "600");
    const maxTxs = BigInt(process.env.QORE_WINDOW_TXS ?? "5");
    const perTx = evmWindowCost({ gas: 3_000_000n, maxFeePerGas: 250_000_000_000n });
    const maxValue = BigInt(process.env.QORE_WINDOW_MAX_UQOR ?? (perTx * maxTxs).toString());
    const msg = openEvmWindowMsg({ sender: acc.cosmos, blocks, maxTxs, maxValue });
    const res = await broadcast(acc, "hybrid", [msg]);
    if (res.code) {
      console.log(`REFUSED code ${res.code}: ${res.rawLog}`);
      process.exitCode = 1;
      return;
    }
    console.log(`opened: ${res.transactionHash}`);
    console.log(`window: ${blocks} blocks, ${maxTxs} txs, ${maxValue} uqor (value plus fees)`);
    console.log("Opening advanced the account nonce; deploy now (wait ~10 s first).");
  },
};

const [cmd, role] = process.argv.slice(2);
if (!cmds[cmd]) {
  console.log("Use: node window.mjs status|register|open [ROLE]   (ROLE = DEPLOYER|GAS|MERCHANT|JUDGE1|JUDGE2)");
  process.exit(cmd ? 1 : 0);
}
cmds[cmd](role).catch((e) => {
  console.error(`error: ${e?.message ?? e}`);
  process.exitCode = 1;
});
