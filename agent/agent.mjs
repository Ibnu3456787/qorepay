// agent.mjs — the QorePay AI agent (QoreChain diana testnet only).
// The agent holds a secp256k1 session key linked on-chain in QorePay with
// per-tx / per-category / daily caps, expiry and revoke — the CONTRACT
// enforces every limit; this code only tries to pay invoices.
// It also keeps a native-lane ed25519 key linked under the chain's own
// authenticator rules (workshop-2 pattern) for native QOR bills.
//
//   node agent.mjs init                  show the three key addresses
//   node agent.mjs whoami                addresses of buyer, agent, gas, merchant
//   node agent.mjs link <perTx> <daily> [hours] [cat:cap,...]
//   node agent.mjs rules                 what the chain enforces for this agent
//   node agent.mjs deposit <QOR>         buyer funds QorePay escrow balance
//   node agent.mjs pay-invoice <id>      agent pays one invoice
//   node agent.mjs run-invoices [maxQOR] [merchant]   batch-pay pending invoices
//   node agent.mjs instruct "<text>"     natural-language instruction
//   node agent.mjs revoke                buyer revokes the agent
//   node agent.mjs balance               balances
//   node agent.mjs status                contract + PQ status
//   node agent.mjs link-native <perTx> <daily> [hours]   native-lane link
//   node agent.mjs pay-native <to> <QOR> [memo]          native-lane bill pay
import { readFileSync, existsSync } from "node:fs";
import { randomBytes } from "node:crypto";
import { createPublicClient, createWalletClient, defineChain, http, parseEther, formatEther } from "viem";
import { privateKeyToAccount } from "viem/accounts";
import { ed25519 } from "@noble/curves/ed25519";
import { StargateClient } from "@cosmjs/stargate";
import {
  EthNativeSigner, deriveUnifiedAccount, generateMnemonic, fetchPqcStatus,
  buildRegisterPqcKeyMsg, signProofOfPossession,
  signAuthenticatorLinkEd25519, linkAuthenticatorMsgs, revokeAuthenticatorMsg,
  buildPhantomExecuteCosmos, fetchAuthNonce, fetchSpendingRules, fetchAuthenticators,
  decodeAuthenticatorExecutions, openEvmWindowMsg,
} from "@qorechain/sdk";
import { evmWindowStatus, evmWindowCost } from "@qorechain/evm";
import { parseInstruction } from "./parse.mjs";

const CHAIN_ID = "qorechain-diana";
const REST = process.env.QORE_REST_URL?.trim() || "https://api-testnet.qore.host";
const RPC = process.env.QORE_RPC_URL?.trim() || "https://rpc-testnet.qore.host";
const EVM_RPC = "https://evm-testnet.qore.host";
const EXPLORER = "https://explore.qore.network/tx/";
const ROOT = "/home/hatch/workspace/qorechain/qorepay";
const ENV_PATH = `${ROOT}/.env`;
const DEPLOY_PATH = `${ROOT}/deployments.json`;

const diana = defineChain({
  id: 9800,
  name: "QoreChain Testnet",
  nativeCurrency: { name: "QOR", symbol: "QOR", decimals: 18 },
  rpcUrls: { default: { http: [EVM_RPC] } },
});

function loadEnv() {
  if (!existsSync(ENV_PATH)) throw new Error(`missing ${ENV_PATH}`);
  return Object.fromEntries(
    readFileSync(ENV_PATH, "utf8").split("\n").filter((l) => /^[A-Z0-9_]+=/.test(l))
      .map((l) => [l.slice(0, l.indexOf("=")), l.slice(l.indexOf("=") + 1).replace(/^"(.*)"$/, "$1")]),
  );
}
const env = loadEnv();
const deployments = existsSync(DEPLOY_PATH) ? JSON.parse(readFileSync(DEPLOY_PATH, "utf8")) : {};
const QOREPAY = (process.env.QOREPAY_ADDRESS ?? deployments.QorePay ?? "").trim();
if (!QOREPAY) console.error("warning: no QorePay address yet (deployments.json missing) — EVM commands will fail until deploy");
const QOREPAY_ABI = JSON.parse(readFileSync(`${ROOT}/contracts/out/QorePay.sol/QorePay.json`, "utf8")).abi;

const pub = createPublicClient({ chain: diana, transport: http() });
const acct = (key) => privateKeyToAccount(key);
const buyerKey = env.QORE_DEPLOYER_PRIVATE_KEY;
const agentKey = env.QORE_AGENT_SESSION_PRIVATE_KEY;
const merchantKey = env.QORE_MERCHANT_PRIVATE_KEY;
const wallet = (key) => createWalletClient({ account: acct(key), chain: diana, transport: http() });
const toUqor = (qor) => {
  if (!/^\d+(\.\d{1,6})?$/.test(String(qor))) throw new Error(`amount in QOR, e.g. 1 or 0.5 (got "${qor}")`);
  const [i, f = ""] = String(qor).split(".");
  return (BigInt(i) * 1000000n + BigInt((f + "000000").slice(0, 6))).toString();
};
const fmtQor = (wei) => `${formatEther(BigInt(wei))} QOR`;
const hex = (b) => Buffer.from(b).toString("hex");

// ---- EVM window: the sending account needs a live window for every EVM tx ----
async function ensureWindow(role) {
  const m = env[`QORE_${role}_MNEMONIC`];
  if (!m) throw new Error(`no QORE_${role}_MNEMONIC in .env`);
  const acc = await deriveUnifiedAccount(m, 0);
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
      chainId: CHAIN_ID,
      accountNumber: BigInt(base.account_number ?? 0),
      sequence: BigInt(base.sequence ?? 0),
      fee: { amount: [{ denom: "uqor", amount: "100000" }], gas: "800000" },
      messages: [msg],
    });
    if (r.code) throw new Error(`window open refused code ${r.code}: ${r.rawLog}`);
    console.log(`  (opened EVM window for ${role}: ${r.transactionHash})`);
    await new Promise((s) => setTimeout(s, 10000));
  } finally {
    transport.disconnect();
  }
}

async function writeEvm(role, key, functionName, args, value = 0n) {
  await ensureWindow(role);
  const w = wallet(key);
  const hash = await w.writeContract({ address: QOREPAY, abi: QOREPAY_ABI, functionName, args, value });
  const receipt = await pub.waitForTransactionReceipt({ hash });
  return { hash, receipt };
}

async function readInvoice(id) {
  const inv = await pub.readContract({ address: QOREPAY, abi: QOREPAY_ABI, functionName: "invoices", args: [BigInt(id)] });
  // tuple: id, merchant, buyer, amount, expiry, paidAt, autoReleaseAt, category, memo, status, subscriptionId
  return {
    id: Number(inv[0]), merchant: inv[1], buyer: inv[2], amount: inv[3],
    expiry: Number(inv[4]), paidAt: Number(inv[5]), autoReleaseAt: Number(inv[6]),
    category: inv[7], memo: inv[8], status: Number(inv[9]), subscriptionId: Number(inv[10]),
  };
}
const STATUS = ["Pending", "Paid", "Released", "Refunded", "Disputed", "Expired"];

// ---- native lane (ed25519 authenticator) ----
const nativeOwner = async () => deriveUnifiedAccount(env.QORE_DEPLOYER_MNEMONIC, 0);
const nativeGas = async () => deriveUnifiedAccount(env.QORE_GAS_MNEMONIC, 0);
const nativeAgentKey = () => {
  const sk = Uint8Array.from(Buffer.from(env.AGENT_ED25519_KEY, "hex"));
  const pk = ed25519.getPublicKey(sk);
  return { sk, pk, wallet: { publicKey: pk, async signMessage(m) { return { signature: ed25519.sign(m, sk) }; } } };
};
async function nativeBroadcast(acc, messages, memo, mode = "hybrid") {
  const a = await fetch(`${REST}/cosmos/auth/v1beta1/accounts/${acc.cosmos}`).then((r) => r.json());
  const base = a?.account?.base_account ?? a?.account ?? {};
  const signer = new EthNativeSigner(acc, { signMode: mode, rest: REST });
  const transport = await StargateClient.connect(RPC);
  const req = { chainId: CHAIN_ID, accountNumber: BigInt(base.account_number ?? 0), sequence: BigInt(base.sequence ?? 0), memo, messages };
  try {
    let gasLimit = 800000;
    try { const sim = await signer.simulate?.(transport, req); if (sim) gasLimit = Math.ceil(Number(sim) * 1.4); } catch { /* default */ }
    const fee = { amount: [{ denom: "uqor", amount: String(Math.ceil(gasLimit * 0.15)) }], gas: String(gasLimit) };
    return await signer.signAndBroadcast(transport, { ...req, fee });
  } finally { transport.disconnect(); }
}

const cmds = {
  async init() {
    console.log(`buyer/deployer  ${acct(buyerKey).address}`);
    console.log(`agent session   ${acct(agentKey).address}  (secp256k1, EVM lane)`);
    console.log(`agent ed25519   ${hex(ed25519.getPublicKey(Uint8Array.from(Buffer.from(env.AGENT_ED25519_KEY, "hex")))).slice(0, 16)}...  (native lane)`);
    console.log(`gas wallet      ${acct(env.QORE_GAS_PRIVATE_KEY).address}`);
    console.log(`merchant        ${acct(merchantKey).address}`);
    console.log("keys live in .env (0600). Fund buyer + gas + merchant via the faucet, then: node agent.mjs link 2 3");
  },
  async whoami() {
    console.log(`buyer       ${acct(buyerKey).address}`);
    console.log(`agent       ${acct(agentKey).address}`);
    console.log(`gas         ${acct(env.QORE_GAS_PRIVATE_KEY).address}`);
    console.log(`merchant    ${acct(merchantKey).address}`);
  },
  async link(perTx, daily, hours = "24", cats = "") {
    const categories = [];
    const caps = [];
    if (cats) {
      for (const part of cats.split(",")) {
        const [name, cap] = part.split(":");
        categories.push("0x" + Buffer.from(name).toString("hex").padEnd(64, "0"));
        caps.push(parseEther(cap));
      }
    }
    const expiry = BigInt(Math.floor(Date.now() / 1000) + Number(hours) * 3600);
    const { hash, receipt } = await writeEvm("DEPLOYER", buyerKey, "linkAgent", [
      acct(agentKey).address, parseEther(perTx), parseEther(daily), expiry, categories, caps,
    ]);
    console.log(`agent linked: ${receipt.status}  tx ${hash}`);
    console.log(`  per payment ${perTx} QOR, per day ${daily} QOR, expires in ${hours}h`);
    console.log(`  ${EXPLORER}${hash}`);
  },
  async rules() {
    const link = await pub.readContract({ address: QOREPAY, abi: QOREPAY_ABI, functionName: "agentLinks", args: [acct(buyerKey).address, acct(agentKey).address] });
    const [perTxCap, dailyCap, spentToday, dayId, expiry, revoked] = link;
    console.log(`agent ${acct(agentKey).address} for buyer ${acct(buyerKey).address}`);
    console.log(`  per payment ${fmtQor(perTxCap)}, per day ${fmtQor(dailyCap)}, spent today ${fmtQor(spentToday)} (day ${dayId})`);
    console.log(`  expires ${new Date(Number(expiry) * 1000).toISOString()}, revoked: ${revoked}`);
  },
  async deposit(qor) {
    const { hash, receipt } = await writeEvm("DEPLOYER", buyerKey, "deposit", [], parseEther(qor));
    console.log(`deposited ${qor} QOR: ${receipt.status}  tx ${hash}`);
  },
  async ["pay-invoice"](id) {
    const inv = await readInvoice(id);
    if (inv.status !== 0) { console.log(`invoice #${id} is ${STATUS[inv.status]}, not payable`); process.exitCode = 1; return; }
    try {
      const { hash, receipt } = await writeEvm("AGENT_SESSION", agentKey, "agentPay", [BigInt(id)]);
      console.log(`invoice #${id} (${fmtQor(inv.amount)} to ${inv.merchant.slice(0, 14)}...): PAID  tx ${hash}`);
      console.log(`  ${EXPLORER}${hash}`);
    } catch (e) {
      console.log(`invoice #${id}: REFUSED BY THE CONTRACT: ${String(e?.message ?? e).slice(0, 300)}`);
      process.exitCode = 1;
    }
  },
  async ["run-invoices"](maxQor, merchant) {
    const nextId = Number(await pub.readContract({ address: QOREPAY, abi: QOREPAY_ABI, functionName: "nextInvoiceId" }));
    const maxWei = maxQor ? parseEther(maxQor) : null;
    const ids = [];
    for (let id = 1; id < nextId; id++) {
      const inv = await readInvoice(id);
      if (inv.status !== 0) continue;
      if (inv.buyer.toLowerCase() !== acct(buyerKey).address.toLowerCase()) continue;
      if (maxWei !== null && inv.amount > maxWei) { console.log(`- #${id}: skip, ${fmtQor(inv.amount)} over max ${maxQor} QOR`); continue; }
      if (merchant && inv.merchant.toLowerCase() !== merchant.toLowerCase()) continue;
      ids.push(BigInt(id));
    }
    if (ids.length === 0) { console.log("no payable pending invoices"); return; }
    console.log(`agent: paying ${ids.length} invoice(s): ${ids.map(String).join(", ")}`);
    const { hash, receipt } = await writeEvm("AGENT_SESSION", agentKey, "agentPayBatch", [ids]);
    console.log(`batch: ${receipt.status}  tx ${hash}`);
    console.log(`  ${EXPLORER}${hash}`);
    for (const id of ids) {
      const inv = await readInvoice(Number(id));
      console.log(`- #${id}: ${STATUS[inv.status]}`);
    }
  },
  async instruct(...words) {
    const text = words.join(" ");
    const cmd = parseInstruction(text);
    console.log(`instruction: "${text}" => ${JSON.stringify(cmd)}`);
    if (cmd.action === "pay") {
      for (const id of cmd.invoiceIds) await cmds["pay-invoice"](String(id));
    } else if (cmd.action === "pay-all") {
      await cmds["run-invoices"](cmd.maxQor, cmd.merchant);
    } else if (cmd.action === "revoke") {
      await cmds.revoke();
    } else if (cmd.action === "status") {
      await cmds.rules();
    } else if (cmd.action === "swap" || cmd.action === "stake" || cmd.action === "perp-open" || cmd.action === "perp-close") {
      console.log(`  module not deployed yet (QoreSwap/QoreStake/QorePerps) — run after the modules deploy`);
      process.exitCode = 1;
    } else {
      console.log(`  ${cmd.reason}`);
      process.exitCode = 1;
    }
  },
  async revoke() {
    const { hash, receipt } = await writeEvm("DEPLOYER", buyerKey, "revokeAgent", [acct(agentKey).address]);
    console.log(`agent revoked: ${receipt.status}  tx ${hash}`);
  },
  async balance() {
    const b = await pub.getBalance({ address: acct(buyerKey).address });
    const g = await pub.getBalance({ address: acct(env.QORE_GAS_PRIVATE_KEY).address });
    const q = await pub.readContract({ address: QOREPAY, abi: QOREPAY_ABI, functionName: "balances", args: [acct(buyerKey).address] });
    console.log(`buyer wallet   ${fmtQor(b)}`);
    console.log(`buyer in QorePay ${fmtQor(q)}`);
    console.log(`gas wallet     ${fmtQor(g)}`);
  },
  async status() {
    console.log(`QorePay   ${QOREPAY || "(not deployed)"}`);
    console.log(`chain     qorechain-diana / EVM 9800 — ${EVM_RPC}`);
    const g = await nativeOwner();
    const st = await fetchPqcStatus({ rest: REST, address: g.cosmos });
    console.log(`guardian  ${g.cosmos}: PQC registered=${st.registered}, proven=${st.possessionProven}`);
  },
  async ["link-native"](perTx, daily, hours = "24") {
    const o = await nativeOwner();
    const k = nativeAgentKey();
    const proof = signAuthenticatorLinkEd25519({ chainId: CHAIN_ID, account: o.cosmos, privateKey: k.sk });
    const msgs = linkAuthenticatorMsgs({
      owner: o.cosmos, chainId: CHAIN_ID, ...proof,
      permissions: ["send"],
      expiryUnix: Math.floor(Date.now() / 1000) + Number(hours) * 3600,
      label: "qorepay native agent",
      spendingRule: { id: "agent", enabled: true, perTxLimit: toUqor(perTx), dailyLimit: toUqor(daily), allowedDenoms: ["uqor"] },
    });
    const res = await nativeBroadcast(o, msgs, "link qorepay native agent");
    console.log(res.code === 0 ? `native agent linked  ${res.transactionHash}` : `REFUSED code ${res.code}: ${res.rawLog}`);
    if (res.code) process.exitCode = 1;
  },
  async ["pay-native"](to, qor, memo = "agent payment") {
    const o = await nativeOwner();
    const g = await nativeGas();
    const k = nativeAgentKey();
    const { nonce } = await fetchAuthNonce({ rest: REST, address: o.cosmos, pubkey: k.pk });
    const msg = await buildPhantomExecuteCosmos({ wallet: k.wallet, relayer: g.cosmos, chainId: CHAIN_ID, account: o.cosmos, to, amount: `${toUqor(qor)}uqor`, nonce });
    let res;
    try {
      res = await nativeBroadcast(g, [msg], memo);
    } catch (e) {
      console.log(`  ${qor} QOR -> ${to.slice(0, 14)}...  REFUSED BY THE CHAIN: ${String(e?.message ?? e).slice(0, 200)}`);
      process.exitCode = 1;
      return;
    }
    if (res.code) { console.log(`  REFUSED code ${res.code}: ${res.rawLog}`); process.exitCode = 1; return; }
    const [x] = decodeAuthenticatorExecutions({ msgResponses: res.msgResponses ?? [], events: res.events ?? [] }, [msg]);
    if (x && !x.success) { console.log(`  REFUSED BY THE CHAIN: ${x.reason || x.vmError || "execution failed"}`); return; }
    console.log(`  ${qor} QOR -> ${to.slice(0, 14)}...  PAID  (${memo})  ${EXPLORER}${res.transactionHash}`);
  },
};

const [cmd, ...args] = process.argv.slice(2);
if (!cmds[cmd]) {
  console.log("QorePay agent — commands: init, whoami, link, rules, deposit, pay-invoice, run-invoices, instruct, revoke, balance, status, link-native, pay-native");
  process.exit(cmd ? 1 : 0);
}
cmds[cmd](...args).catch((e) => {
  console.error(`error: ${e?.message ?? e}`);
  process.exitCode = 1;
});
