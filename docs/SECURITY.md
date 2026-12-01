# QorePay — Security Notes

> Testnet-only demo for the QoreChain "Build Before Q-Day" fest. **No audit, no
> mainnet, no real funds.** Everything below is stated honestly so the jury can
> weigh it; nothing is hidden behind marketing language.

## What is actually enforced on chain

- **Invoice-only agent payments.** The agent session key can only pay invoices
  (exact amount, named merchant). It cannot send funds to an arbitrary address.
- **Caps enforced by `QorePay.sol`, not by agent code:** per-payment cap,
  per-category cap, daily cap, expiry, revoke. Verified live: an over-cap
  batch payment was refused per-invoice without reverting the batch, a revoked
  agent's payment reverted with "agent revoked", and a non-agent's payment
  reverted with "agent not linked" (`ONCHAIN-EVIDENCE.md` §3, §5).
- **Escrow + bonded-judge disputes.** Judge bond 0.5 QOR; appeal bond 0.1 QOR;
  appeal window 1 hour; a judge overturned on appeal loses half their bond
  (0.25 QOR) to the appellant. Verified live (§4): judge 1 ruled RELEASE,
  judge 2 overturned to REFUND, judge 1 was slashed 0.25 QOR.
- **Q-Day Survivor / PQ guard.** Above `PQ_THRESHOLD` = 5 QOR, every release
  or dispute execution needs a guardian ML-DSA-87 signature verified on chain
  by the `pqcVerify` precompile (`0x…a01`), with the guardian key checked via
  `pqcKeyStatus` (`0x…a02`) — registered AND proven — and a chain nonce that
  increments per use (replay-protected). Verified live (§5): an empty-signature
  6 QOR release reverted with `BadPqcSignature()`; the real ML-DSA-87
  signature succeeded. A leaked classical key alone moves nothing above 5 QOR.
- **Money movement follows checks-effects-interactions.** In `QorePay.sol`,
  `_release` / `_refund` / `withdrawFunds` update state (status, balances)
  before the external `call`. The breadth modules (`QoreSwap`, `QoreStake`,
  `QorePerps`) additionally carry a local `nonReentrant` modifier.
  `QorePay.sol` itself has no reentrancy guard — see "Known limitations".
- **Perps fail closed.** Positions close against a house pool (5 QOR funded at
  deploy); a close whose payout exceeds the pool reverts instead of paying
  partially. Liquidation requires equity ≤ 10% of margin.

## Honest limitations (do not use as-is on mainnet)

1. **Demo oracle.** `QoreOracle` is a deployer-controlled price feed
   (`setPrice`, `onlyOwner`). There is no decentralized feed, no TWAP, no
   staleness check. The deployer can move the perps price at will, which
   decides liquidations and PnL. This is stated in the contract source itself
   and in `MODULES.md`. A production version needs a real oracle + a
   max-deviation guard.
2. **Single guardian.** The PQ guard trusts one guardian address (the
   deployer). If the guardian's mnemonic leaks, the attacker holds both the
   classical key and the ML-DSA-87 key (derived from the same mnemonic), and
   the guard falls. A production version needs a guardian multisig or
   rotation + timelock.
3. **No reentrancy guard on `QorePay.sol`.** The code follows
   checks-effects-interactions and all 85 Foundry tests pass, but there is no
   `nonReentrant` modifier on `QorePay` entry points. A reentrancy review is
   still owed before any mainnet use.
4. **No formal audit.** The contracts were tested with 85 Foundry unit tests
   and proven with real testnet transactions (see `ONCHAIN-EVIDENCE.md`), but
   no external audit or fuzz campaign has been run.
5. **Judge liveness.** Disputes need a registered judge to rule and a second
   judge for appeals. If no judge acts, funds sit in escrow until
   `finalizeRuling` after the appeal window; there is no automatic
   judge-assignment or timeout escalation.
6. **Mock stablecoin.** `QoreUSD` (qUSD) is a mock with owner mint — it is
   not a real stablecoin and must never be treated as one.
7. **Centralized pieces.** The web UI and the MCP server are read-only
   conveniences; the agent's natural-language parser is deterministic
   (no LLM in the payment path), which is a feature, not a gap.

## Key handling

- All accounts are throwaway testnet accounts. Keys live only in
  `qorepay/.env` (mode 600, gitignored, never committed). Never reuse a
  testnet key on mainnet. Test QOR has no value.
