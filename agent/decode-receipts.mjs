// decode-receipts.mjs — decode event logs of given tx hashes against QorePay ABIs.
// Usage: node decode-receipts.mjs <txhash> [<txhash> ...]
import { readFileSync } from "node:fs";
import { createPublicClient, http, defineChain, decodeEventLog, formatEther } from "viem";

const ROOT = "/home/hatch/workspace/qorechain/qorepay";
const EVM_RPC = "https://evm-testnet.qore.host";
const chain = defineChain({ id: 9800, name: "qorechain-diana", nativeCurrency: { name: "QOR", symbol: "QOR", decimals: 18 }, rpcUrls: { default: { http: [EVM_RPC] } } });
const pub = createPublicClient({ chain, transport: http(EVM_RPC) });

const contracts = ["QorePay", "QoreUSD", "QoreOracle", "QoreStake", "QoreSwap", "QoreNFT", "QoreMarket", "QorePerps"];
const abis = {};
for (const c of contracts) {
  try { abis[c] = JSON.parse(readFileSync(`${ROOT}/contracts/out/${c}.sol/${c}.json`, "utf8")).abi; } catch {}
}
const deployments = JSON.parse(readFileSync(`${ROOT}/deployments.json`, "utf8"));
const addrToName = Object.fromEntries(Object.entries(deployments).filter(([, v]) => typeof v === "string" && v.startsWith("0x") && v.length === 42).map(([k, v]) => [v.toLowerCase(), k]));

function fmt(v) {
  if (typeof v === "bigint") return `${formatEther(v)} QOR (${v})`;
  if (typeof v === "string" && v.startsWith("0x") && v.length === 42) return v;
  return String(v);
}

for (const hash of process.argv.slice(2)) {
  const r = await pub.getTransactionReceipt({ hash });
  console.log(`\n== ${hash}  status=${r.status} block=${r.blockNumber} ==`);
  for (const log of r.logs) {
    const name = addrToName[log.address.toLowerCase()] ?? log.address;
    let decoded = null;
    for (const [c, abi] of Object.entries(abis)) {
      try { decoded = decodeEventLog({ abi, data: log.data, topics: log.topics }); break; } catch {}
    }
    if (decoded) {
      const args = Object.entries(decoded.args).map(([k, v]) => `${k}=${fmt(v)}`).join(", ");
      console.log(`  [${name}] ${decoded.eventName}(${args})`);
    } else {
      console.log(`  [${name}] <undecoded> topics=${log.topics[0]}`);
    }
  }
}
