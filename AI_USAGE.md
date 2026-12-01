# AI_USAGE.md — How AI was used to build QorePay

> For the **Best AI-Native Build** special award. This file documents the
> workflow honestly: what the human decided, what AI agents did, and how the
> result was checked. Nothing here was generated and submitted blind.

## Human direction (Habib / ModtDoctor Team)

- Chose the fest (QoreChain "Build Before Q-Day"), the track (Advanced A:
  agents), and the concept: quantum-safe AI-agent invoice payments.
- Set the requirements: invoices + escrow + bonded-judge disputes, on-chain
  agent limits (per-payment / per-category / daily / expiry / revoke), the
  Q-Day Survivor drill (leaked classical key must move nothing), and the
  breadth modules (swap, NFT marketplace, staking from real fees, perps
  up to 100x) — after a competitor review that showed the strongest rival
  (Qrow) had no invoices, no disputes, and no agent registry.
- Made every go/no-go decision: track choice, contract design trade-offs,
  what to cut when a flow could not be proven on chain (cut, never faked),
  and the final submission.
- Performed the steps only a human can do: the fest registration (GitHub, X
  verification tweet, QoreX wallet), the faucet claim, and the dashboard
  Terms of Service acceptance.

## AI agents (Muse, multi-agent workflow)

- **Build coordinator agent:** wrote the 8 contracts (`QorePay.sol`,
  `QoreUSD.sol`, `QoreSwap.sol`, `QoreNFT.sol`, `QoreMarket.sol`,
  `QoreStake.sol`, `QorePerps.sol`, `QoreOracle.sol`), the 85 Foundry tests,
  the Node.js agent (EVM session key + native ed25519 authenticator +
  deterministic natural-language parser), the MCP read-only config, and the
  web UI pages — from the human's written specification in `PLAN.md`.
- **Phase-3 coordinator agent:** deployed all 8 contracts to the diana
  testnet, ran every end-to-end flow as real transactions, wrote
  `ONCHAIN-EVIDENCE.md`, verified the deployed bytecode against the local
  build, wired the deployed addresses into the UI, and cut the demo video.
- **Specialist checks:** competitor research, Hallmark PQ-verification
  analysis, and UI render checks were each done by a focused agent and
  cross-checked against the chain (explorer / RPC) rather than trusted on
  word.

## How the AI output was checked (the part that matters)

1. **Tests first, then chain.** 85/85 Foundry tests pass (`forge test`,
   re-run at completion). Then every claimed flow was executed as a real
   testnet transaction and recorded with its hash in `ONCHAIN-EVIDENCE.md`.
2. **No simulated results.** The evidence file's rule: a flow that could not
   be proven is marked CUT, not claimed. Reverted calls are recorded as
   reverts (e.g. the empty-signature 6 QOR release reverting with
   `BadPqcSignature()` is itself the proof the guard works).
3. **Independent bytecode check.** The deployed runtime code was compared
   byte-for-byte with the local build (`cast code` vs `forge build` output):
   2 contracts match exactly, 6 match except constructor-immutable address
   slots, with identical metadata tails (§9 of the evidence file).
4. **Human review of the risky parts.** The PQ-guard message format, the
   dispute bond/slash economics, and the oracle limitation were reviewed by
   the human before deploy; the oracle being deployer-controlled is
   documented in `docs/SECURITY.md` rather than hidden.

## What AI did not do

- No AI agent touched mainnet, real funds, or the human's personal accounts.
- No AI agent submitted the project or accepted legal terms — the human did.
- No AI-generated code was trusted without a test or a transaction proving
  it: the deployment, the flows, and the video all show real chain state.
