# QorePay — the agent does everything

Quantum-safe AI-agent invoice payments on QoreChain (diana testnet), plus
swap/spot, an NFT marketplace, staking/earning from real fees, and
perpetuals/futures — all driven by the AI agent under on-chain limits, every
payment through invoice + escrow rails.

Built for **Build Before Q-Day** (QoreChain Association), **Advanced Track A
(agents)**. Solo builder: Habib / ModtDoctor Team.

- Fest: https://build.qorechain.io — deadline **2 Dec 2026 23:59 UTC
  (3 Dec 06:59 WIB)**
- Project page: https://build.qorechain.io/p/qorepay-2
- Live demo: https://ibnu3456787.github.io/qorepay/
- Testnet: `qorechain-diana`, EVM chain id **9800**
- Licence: MIT

## Try it in 2 minutes

No install, testnet only — test QOR has no value.

1. **Get test QOR.** Open the faucet https://dashboard.qorechain.io/faucet
   and claim (100 QOR / 24h / account).
2. **Open the live demo** (link above). It reads the QoreChain diana testnet
   (EVM chain 9800) directly — you can browse all 13 on-chain invoices,
   disputes and agent links without connecting a wallet.
3. **Connect QoreX.** Click Connect and choose QoreX (or any injected
   wallet). Make sure the network is QoreChain Testnet (9800) and your
   account has an open EVM window (the demo shows your window status).
4. **Create an invoice.** As a merchant, register a store name, then create
   an invoice for a buyer address (amount, category, memo).
5. **Let the agent pay.** As the buyer, deposit QOR into QorePay, link an
   agent session key with caps (e.g. 2 QOR per payment, 10 QOR per day),
   and pay the invoice — the contract refuses anything over the caps.
6. **Release or dispute.** The merchant confirms delivery to release the
   escrow, or the buyer opens a dispute and a bonded judge rules (with an
   appeal window). Releases above 5 QOR additionally need an ML-DSA-87
   post-quantum guardian signature.

Every step above is already proven on chain — transaction hashes for the
invoice, escrow, dispute, subscription and Q-Day Survivor flows are in
`ONCHAIN-EVIDENCE.md`.

## What makes it different

- **Invoices, not blind sends.** A merchant issues an invoice; the agent
  pays it — and *only* it. The agent cannot send money to an arbitrary
  address.
- **Limits live on chain.** Per-payment cap, per-category cap, daily cap,
  expiry, revoke — enforced by `QorePay.sol`, not by the agent's code.
- **Escrow + bonded-judge disputes.** Pay → escrow → release on delivery
  (or auto-release). Disputes go to a bonded judge, with an appeal window
  and a final second ruling; a judge overturned on appeal loses half
  their bond.
- **Q-Day Survivor.** High-value release / dispute execution needs a
  guardian ML-DSA-87 signature verified on chain by the `pqcVerify`
  precompile. A leaked classical key alone moves nothing.
- **Breadth:** swap/spot AMM, NFT marketplace (buys flow through invoices),
  staking whose yield comes only from real trading fees, and simplified
  perps/futures up to 100x with a demo oracle (documented honestly).
- **Natural language:** "pay invoice #12", "pay all invoices under 2 QOR",
  "swap 2 QOR to qUSD" — deterministic parser, no LLM dependency.

## Repo layout

```
contracts/   QorePay.sol + QoreUSD.sol + breadth modules (Foundry, solc 0.8.28)
agent/       Node.js agent (EVM session key + native ed25519 authenticator)
mcp/         read-only MCP config + query guide
apps/web     create-qorechain-dapp app (QoreX connect) — generated, structure kept
ONCHAIN-EVIDENCE.md  every transaction hash, verified on the diana testnet
docs/SECURITY.md     honest security notes + known limitations
demo/        demo script + video
```

## Quick start (testnet only)

```sh
# 0. Install dependencies first (forge-std is not committed)
cd contracts && forge install
# 1. Contracts: tests (no chain needed)
forge test

# 2. Accounts are throwaway testnet accounts in qorepay/.env (0600, never
#    committed). Fund them at https://dashboard.qorechain.io/faucet
#    (100 QOR / 24h / account): deployer, gas, merchant, judge1, judge2.

# 3. Register PQ keys + open EVM windows
cd ../agent && node window.mjs register DEPLOYER && node window.mjs open DEPLOYER

# 4. Deploy
cd ../contracts && forge script script/DeployQorePay.s.sol \
  --rpc-url qorechain_testnet --broadcast
#    -> write the addresses into deployments.json

# 5. Link the agent and pay
cd ../agent
node agent.mjs deposit 20
node agent.mjs link 2 3 24 bills:1,goods:2
node agent.mjs instruct "pay all invoices under 2 QOR"
```

## Testnet addresses

See `deployments.json` and `ONCHAIN-EVIDENCE.md`
for every transaction hash.

Deployed contracts (testnet `qorechain-diana`, EVM chain 9800):

| Contract | Address |
|---|---|
| QorePay | `0x3C9d8E79464e83C84AbFF84666E76ACf02B020bE` |
| QoreUSD | `0x636F33aEdAE8941dCAA5c79F76d0785126F37138` |
| QoreOracle | `0x965754D107D945D685cf2F1c394E90Dea7988695` |
| QoreStake | `0xcd675CA6Bca1430dCAD5F02986c05ACb6D97bCc2` |
| QoreSwap | `0x38d4f617b1886A8B409dDEc07D6e3125c64eBD62` |
| QoreNFT | `0xCFc494A9f8c0040fB4bCb169Bf8FC69A55cA3AD7` |
| QoreMarket | `0x8aB11476DeE9ce15d1c5c56EA9b3561455eA0E30` |
| QorePerps | `0xAe926359023959884bDCe051dCd22754fcF43E17` |

## Safety

Testnet-only throwaway accounts. Never commit `.env` or key files. Never
reuse a testnet key on mainnet. Test QOR has no value.

## Fest submission

Submitted to QoreChain Build Before Q-Day (Advanced Track A: Post-Quantum AI Agents) on 1 Dec 2026.
Project page: https://build.qorechain.io/p/qorepay-2
