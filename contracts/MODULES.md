# QorePay Breadth Modules

Four fresh modules built from scratch for the QorePay entry to the QoreChain
"Build Before Q-Day" hackathon (Track Advanced A: agents; deadline 3 Dec 2026
06:59 WIB). All contracts live in `contracts/src/`; all tests in
`contracts/test/`. Nothing was copied from `~/workspace/qorechain/build-before-qday/`.

Chain: QoreChain diana testnet, EVM chain id 9800, 1 QOR = 1e18 wei (native).
**Testnet only. No mainnet, no real funds.**

| Module | Contract(s) | Deployed address (diana testnet, EVM 9800) |
| --- | --- | --- |
| Swap | `QoreSwap.sol` | `0x38d4f617b1886A8B409dDEc07D6e3125c64eBD62` |
| NFT + Market | `QoreNFT.sol`, `QoreMarket.sol` | `0xCFc494A9f8c0040fB4bCb169Bf8FC69A55cA3AD7`, `0x8aB11476DeE9ce15d1c5c56EA9b3561455eA0E30` |
| Staking | `QoreStake.sol` | `0xcd675CA6Bca1430dCAD5F02986c05ACb6D97bCc2` |
| Perps + Oracle | `QorePerps.sol`, `QoreOracle.sol` | `0xAe926359023959884bDCe051dCd22754fcF43E17`, `0x965754D107D945D685cf2F1c394E90Dea7988695` |
| Core | `QorePay.sol`, `QoreUSD.sol` | `0x3C9d8E79464e83C84AbFF84666E76ACf02B020bE`, `0x636F33aEdAE8941dCAA5c79F76d0785126F37138` |

Test counts (all green, `forge test`: **85 passed, 0 failed** — includes the
25 pre-existing `QorePay.t.sol` tests, untouched and still green):

| Suite | Tests |
| --- | --- |
| `QorePay.t.sol` (pre-existing, untouched) | 25 |
| `QoreStake.t.sol` | 14 |
| `QoreSwap.t.sol` | 15 |
| `QoreMarket.t.sol` (NFT + market) | 12 |
| `QorePerps.t.sol` (perps + oracle) | 19 |
| **Total** | **85** |

Deploy order (dependency chain): `QoreUSD` → `QorePay` → `QoreOracle` →
`QoreStake` → `QoreSwap(qusd, qorePay, stake)` → `QoreNFT` →
`QoreMarket(nft, qorePay)` → `QorePerps(oracle, qorePay, stake)`. After
deploying, the staking owner must call `QoreStake.setFeeSource(swap, true)`
and `setFeeSource(perps, true)` — otherwise fee forwarding reverts.

## 1. QoreSwap — constant-product AMM, QOR ↔ qUSD

- Real pool, x·y=k, with LP shares (minimal in-contract ledger, transferable
  via `transferLp`). First liquidity sets the price (`sqrt(qor·usd)` shares);
  later adds must match the pool ratio (only the exact ratio amount of qUSD
  is pulled).
- Fees: 0.3% on the input. 0.2% stays in the pool (LPs, via the curve);
  0.1% goes to staking as **real QOR** via `QoreStake.notifyReward`.
  QOR→qUSD forwards the 0.1% immediately; qUSD→QOR accrues it in qUSD
  (`pendingUsdFees`) and anyone may call `sweepUsdFeesToStake()` to convert
  it through the pool fee-free and forward the QOR to staking.
- `swapExactQorForUsd` / `swapExactUsdForQor` (spot buy/sell) with
  `minOut` slippage protection; `quoteQorForUsd` / `quoteUsdForQor` views.
- Agent swaps (`agentSwapQorForUsd`, `agentSwapUsdForQor`) check the caller's
  QorePay agent link — perTxCap ≥ swap size in QOR terms, not expired /
  revoked — and enforce a per-agent daily margin-spend tracker inside
  QoreSwap itself (same `dayId = timestamp / 1 days` pattern as QorePay;
  daily limit = the link's `dailyCap`). For qUSD→QOR the cap size is the
  spot QOR value of the input. The agent pays with its own funds;
  QorePay's own `spentToday` is untouched (invoice-only tracker).

## 2. QoreNFT + QoreMarket — NFT sale over the QorePay escrow rail

- `QoreNFT`: minimal ERC721 written from scratch (no external libs) —
  `mint` (owner-only), `approve` / `setApprovalForAll` / `transferFrom` /
  `safeTransferFrom` (with ERC721Receiver check), `tokenURI`.
- `QoreMarket`: the seller (a registered QorePay merchant) creates a
  QorePay invoice for a specific buyer at the NFT price, then
  `list(tokenId, invoiceId)`. The market verifies the invoice (merchant ==
  seller, status Pending, amount > 0) and takes custody of the NFT; the
  listing price IS the invoice amount.
- Buyer / linked agent pays via `QorePay.agentPay` (escrowed in QorePay).
  Once the invoice is Released, anyone may call `claimAfterRelease` — the
  market re-checks the invoice status on QorePay and transfers the NFT to
  the invoice buyer. If the dispute path refunds (Refunded) or the invoice
  expires unpaid (Expired), the seller reclaims via `reclaim`. While Paid
  or Disputed the NFT stays locked in the market. The market never holds
  payment funds and never sets prices — the QorePay invoice is the single
  source of truth.

## 3. QoreStake — yield from real fees only

- Stake native QOR; rewards accrue pro-rata per share
  (`accRewardPerShare`, 1e18 scale); `claim()`, `unstake()`.
- **Rewards = actual fees collected, nothing else.** `notifyReward` is
  callable only by owner-whitelisted protocol contracts (QoreSwap, QorePerps)
  and only with matching `msg.value`. No trading → no rewards. No inflation,
  no minting, no emission schedule — nothing is printed from nothing.
- Fees arriving while nobody is staked are held as `pendingRewards` and
  folded into the next distribution once staking exists. Sub-wei rounding
  dust stays in the contract (verified in tests: 1 wei dust on a 10-QOR
  stake). Direct QOR transfers are rejected so funds cannot get stuck
  outside the accounting.

## 4. QorePerps + QoreOracle — simplified but real perps / dated futures

- `QoreOracle`: **demo oracle — the mark price is set by the deployer
  (owner) via `setPrice`.** There is no decentralized feed behind it on
  this testnet. Anyone demoing can move the price to test PnL and
  liquidations, but it must never be presented as a production feed:
  whoever holds the owner key controls every position's settlement price.
  A production version would read an aggregated on-chain feed and bound
  per-block moves. Price units: qUSD per 1 QOR, 18 decimals.
- `QorePerps`: isolated margin, linear PnL =
  `(exit-entry)/entry · notional · sideSign`, `notional = margin · leverage`.
  A trader can never lose more than their margin.
- **Leverage cap: NOT lowered — 100x kept.** All math is uint256/int256
  with realistic bounds (margin ≤ ~1e6 QOR, price moves ≤ ~1e6× keep every
  intermediate far below 2²⁵⁵), so 100x needs no reduction. A 100x
  position is liquidated by a ~0.9% adverse move — that is the honest
  consequence of 100x, not a bug.
- House-counterparty model: the deployer funds the PnL pool via
  `fundPool()`; trading losses accrue to it, wins are paid from it.
  A close whose payout exceeds the available pool **reverts**
  ("insufficient pool") — fail closed, never pay what is not there.
- Liquidation: equity (margin + PnL) ≤ 10% of margin. Anyone may
  liquidate; the liquidator earns **5% of the remaining equity**, the
  trader keeps the other 95% of what is left. No close fee on liquidations.
- Funding-lite: on close, a position on the majority side of open interest
  pays `notional · |skewBps| / 1,000,000` (max 1% of notional), where
  `skewBps = (longOI − shortOI) · 10000 / (longOI + shortOI)`; the fee
  accrues to the house pool. The minority side pays nothing and, in this
  simplified model, receives no funding payout — the fee is a skew charge,
  not a peer-to-peer transfer.
- Fees: 0.1% of notional on open (deducted from the sent value, so
  effective margin = `msg.value · 1000 / (1000 + leverage)`) and 0.1% of
  notional on close (deducted from the payout). Both are forwarded as real
  QOR to `QoreStake.notifyReward` — the same fee stream that funds
  staking yield.
- Dated futures: `expiry == 0` is a perp; `expiry > 0` must be closed by
  expiry and is settled by anyone via `settleExpired` after expiry, at the
  then-current mark price.
- Agent positions: `openPositionForAgent` checks the QorePay link
  (perTxCap ≥ margin sent, not expired/revoked) and enforces a per-agent
  daily margin-spend tracker inside QorePerps (same `dayId` pattern;
  daily limit = the link's `dailyCap`).

## Nothing cut

No module was cut and no cap was lowered. The only deliberate
simplifications (all documented in the contract headers above): the oracle
is deployer-controlled (demo); funding-lite charges the majority side only
(no peer-to-peer funding payout); the perps house pool must be funded by
the deployer or winning closes revert fail-closed.
