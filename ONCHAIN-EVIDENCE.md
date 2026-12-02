# QorePay — On-Chain Evidence (QoreChain "Build Before Q-Day", Advanced Track A: Agents)

> Every flow below is a REAL transaction on the QoreChain diana testnet (EVM chain 9800).
> Explorer: https://explore.qore.network (switch to Testnet). REST: https://api-testnet.qore.host
> Nothing here is simulated, mocked, or invented. A flow that could not be proven is marked CUT, not claimed.

## 0. Accounts (testnet-only throwaways)

| Role | qor1 address | 0x address |
|---|---|---|
| Deployer / buyer / guardian | `qor1zz3ayvd83qzsju9nlm6y5w3pne0a8q68rc5yat` | `0x10A3d231a788050970B3FEF44a3a219e5fD38347` |
| Gas wallet (native relayer) | `qor1q6zjdyg0trl7waftz6kl92gq3n670xzypz2s5u` | `0x068526910f58fFE7752b16ADf2A9008Cf5e79844` |
| Merchant | `qor1985uyp6rqs9qp075yv5kehlmp0rjfpa3lvxwd6` | `0x29E9C20743040a00bFd423296cdffB0Bc72487B1` |
| Judge 1 | `qor1vyrufq4wy6j8hsg9jzw7p7x5edulhgypaqv2mc` | `0x6107c482ae26a47bc105909De0f8d4CB79fba081` |
| Judge 2 | `qor10dm5fsa6qgd0mn8hydhxp979wtvnkmdnqtm4x5` | `0x7B7744c3BA021aFdccf7236e6097c572d93b6Db3` |
| Agent session key (secp256k1, EVM) | `qor159tsr53k4enx6vtf7q80nkzd93elq5e9zude4t` | `0xA15701d236ae666D3169F00eF9d84D2C73F05325` |

Funding: faucet allows ONE 100 QOR claim per 24h per signed-in account. Only the deployer was funded
(tx `BC3B39CC10747F196B6B9BC862A25D215A8AE7860CEF476344A13A6BA4E6B6EF`, block #11067150;
also delivered 1000 fUSD + 0.5 fETH + 0.02 fBTC test tokens). The deployer distributed 5 QOR each to
gas / merchant / judge1 / judge2 and 3 QOR to the agent session key (see §1).

## 1. Funding + PQ-key registration (native lane)

| Step | Tx hash | Result |
|---|---|---|
| Faucet claim 100 QOR → deployer | `BC3B39CC10747F196B6B9BC862A25D215A8AE7860CEF476344A13A6BA4E6B6EF` | code 0, block #11067150 |
| Deployer PQ key registered (ML-DSA-87) | `0D7EFBFD1BBF0E2CA60F30A217A0187BD769A3934A4C121CC0DC1D3CEECD4EEF` | registered |
| Send 5 QOR → gas wallet | `12A5808C2100D3A6576B827E6DD362A7B12C2D065E0B95550D091FA6AF3D450B` | code 0 |
| Send 5 QOR → merchant | `10485D24819FA18018074A2126851A20789D68F2B414DFD8E92BF6C20684E8C2` | code 0 |
| Send 5 QOR → judge 1 | `1FBB6D7B96D76BB41D87C0707C2044ABBA73E9596B0A7B9959FDB33763084ED0` | code 0 |
| Send 5 QOR → judge 2 | `F49EE9E99DB146BCB529F3341EF95EA8E5AF869ACC12D0E755CDD9A63900544C` | code 0 |
| Send 3 QOR → agent session key | `0B51063D5FDF11BFEA50D9EEBA3826A5ADBF4EBAEE4C1E9F8FE71A0E1D99F88C` | code 0 |
| Gas PQ key registered | `11AB314CCDA154CD189DDF0CBA20F8797AB533A2818BD2989F51FC1FF6EC73A6` | registered |
| Merchant PQ key registered | `E54201947C420677F0D1F04C6A21B13FC20DA0EF415787CE3BB68E851D1E3697` | registered |
| Judge 1 PQ key registered | `0E79D3032549A074AB3AD034429AC9377221C5E347CDCBC339C5D175CEABEFFA` | registered |
| Judge 2 PQ key registered | `C406CC0E11073F889D93140A7914DDF7764CA426ED4FC6504E0A10C2BDF6F1CF` | registered |
| Agent session PQ key registered | `914AB294284188FCE2B1705187F94E5B6C9D179DCF1CA8F8B746EC59A99E2FD6` | registered |

Verified balances after distribution: deployer 79.42 QOR, gas/merchant/judge1/judge2 5 QOR each, agent session 3 QOR.

## 2. Deployments (EVM chain 9800)

Deployer EVM window opened (tx `0B6DC7FA4CE09A364C1D18F9D85B80308E338E63F5C6A87391DC9957BC4ACC2F`, 600 blocks / 12 txs / 9 QOR budget).
All 11 deploy+config txs succeeded in one `forge script` broadcast.

| Contract | Address | Deploy tx |
|---|---|---|
| QoreUSD (mock stablecoin qUSD) | `0x636F33aEdAE8941dCAA5c79F76d0785126F37138` | `0x2543c77813884316ce824fded1ff395c4470a22f698978c008c29a783325591b` |
| QorePay (invoices + escrow + disputes + agent keys + PQ-guard) | `0x3C9d8E79464e83C84AbFF84666E76ACf02B020bE` | `0xaa2fe4749e6fb6ec83955ab99ef076cd91ce88ad9ece9675bbd309c926e1a6e9` |
| QoreOracle (demo price feed, 100 qUSD/QOR) | `0x965754D107D945D685cf2F1c394E90Dea7988695` | `0xa1ef0d8d8d1b175778299b2dc28b00f80af1bdb9adbbb2f9ed430ee492ee059c` |
| QoreStake (fee-funded yield) | `0xcd675CA6Bca1430dCAD5F02986c05ACb6D97bCc2` | `0x3ebff9985b718009c047a3f8f773203da4054d9570baf9818cedea0d6906a5a9` |
| QoreSwap (AMM QOR↔qUSD, 0.3% fee) | `0x38d4f617b1886A8B409dDEc07D6e3125c64eBD62` | `0x50ad1424123eb1e8e5b673cca2855e9ce6e2b87387407498e79ac8e990ef4003` |
| QoreNFT (ERC721) | `0xCFc494A9f8c0040fB4bCb169Bf8FC69A55cA3AD7` | `0x3840d6818e7ed626d5db763d642f2b8b03f2b3149c62d72d295821056f1212ae` |
| QoreMarket (NFT marketplace via invoices) | `0x8aB11476DeE9ce15d1c5c56EA9b3561455eA0E30` | `0x25deed58da6e9c3c76743ca2b6c9b5bb42cee7d4f620d7f8758ccf63b2920abb` |
| QorePerps (perps/futures up to 100x) | `0xAe926359023959884bDCe051dCd22754fcF43E17` | `0x84c1e4db688d675ab790e88514814b5a225423c7e22b6b50c86cd279511e23e5` |

Post-deploy config (same broadcast): `QoreStake.setFeeSource(swap, true)` tx `0x9c28d31754195c62282c8921f984313fa691a4a75d6edf9310629ffc689892b6`;
`QoreStake.setFeeSource(perps, true)` tx `0x31a3dfc6de0010ae4e76785cb0442e63998caa59d6891027f5a66bc51393535b`;
`QorePerps.fundPool{value: 5 QOR}` tx `0x2bd1780d2cf1a0b1091d1b52c5f67e531aaa1b1cd9ed36d04aac3795123377a1`.
Verified on-chain: guardian = deployer `0x10A3d231a788050970B3FEF44a3a219e5fD38347`; oracle price = 100e18;
`feeSources(swap)` = true, `feeSources(perps)` = true; perps pool balance = 5 QOR.
Deployer QOR after deploy: 73.376 QOR.

## 3. Core E2E — invoice → agent pay → escrow → release

Setup (1 Dec 2026): merchant registered "ModtDoctor Store" (tx `0xfce8eb979c566ba94217057f91f652fb8448455afff3d9ba2da8d277a004278d`);
judge 1 registered + 0.5 QOR bond (tx `0x01d5a2e5922c9f9ee669e060987bc47e9964a5e0917b0b6b57d3a06e47e1d284`);
judge 2 registered + 0.5 QOR bond (tx `0xc9026f9ea55ae337651838846436354dbb5b75eaa70ed9523eaee8db83ed20d8`);
buyer deposited 20 QOR into QorePay (tx `0x3a467292a687b8ba882cbf2c39d3956273ebc81a01611063d9fe25eafe675f7b`);
agent linked: per-tx cap 2 QOR, daily cap 10 QOR, 24h expiry, category caps goods 2 / bills 1
(tx `0x96f4ab847df7523e88fc154bf22c432cce3f67bf82439c7c6d244665a5b07e27`).

| Step | Tx hash | Result |
|---|---|---|
| Invoice #1 created by merchant: 0.8 QOR, goods, "wireless headphones" | `0x680325e105642ad61c8a5b646cc8a92f805b018ac619d94118fb6919b88ea384` | Pending |
| Agent pays #1 (under caps) | `0xf991fbdabb0118f41709aebbf06cde38fecc714269e16612995cd528de0f91df` | Paid |
| Merchant confirmDelivery #1 (empty PQ sig — 0.8 < 5 QOR threshold) | `0xc53f2ad56eefcad08812a020c334eaeec73d175a80876528e362d26f19c2e66c` | Released (status 2); merchant QorePay balance 5.5545 QOR |

NL instruction (flow f): `node agent.mjs instruct "pay invoice #2"` → parser returned
`{"action":"pay","invoiceIds":[2]}` and paid invoice #2 (0.5 QOR, bills, "server hosting bill"):
create tx `0xb5a65a84b227526ea64c3f97c4ec94f959a1f6d9372e42bbb7384b6b2a1f42fc`,
pay tx `0x66b84a53b64ed7f95144c09d27554a150826856f30dd2f20fc201ac31e243c8c`.

Auto-release (1h after payment): merchant `claimRelease #2` tx
`0x704ab7af69445815cb84d7f0174665d073b2bf4c41464bff5397913a31dcf167`
(block #11070134, status 1) emitted `InvoiceReleased(#2, merchant 0x29E9C20743040a00bFd423296cdffB0Bc72487B1, 0.5 QOR)`;
invoice #2 status now 2 (Released), verified on-chain.

Batch pay (flow e): invoices #3 (0.6 QOR goods), #4 (2.5 QOR goods — over the 2 QOR per-tx cap),
#5 (0.7 QOR bills) created in txs `0x6547bb6a35a56684f59199e774f81dad438926a022e3796582130e720b2a34ae`,
`0xc3838e6289a327e963fc15d2bb99c7c02e42fb21fa97c8d3b481a97fc90e5a5d`,
`0x302936bbfb749f5f93e22fddf4bebebaff243264de033d882ebea555e3eb88f0`; one batch tx
`0x8668cc47b335939d24350652e83a455cff08665b2e1d125bf6d020f095f7983f` (block #11067676) emitted
`InvoicePaid #3 (0.6 QOR)`, `InvoicePayRefused #4 ("over per-tx cap")`, `InvoicePaid #5 (0.7 QOR)`.
The batch did NOT revert on the refusal — #4 stayed Pending, exactly as designed.

## 4. Disputes — ruling → appeal → final ruling (judge slash)

Invoice #6 (1 QOR goods, "keyboard"): created tx `0xe7c6ffbf9565ae53bfcf77eb217fc5e279246abfd4ec6205cd78151b81333c48`,
agent paid tx `0xbd78d3ea4f81bf865ebe096867502e421218d4035b2ee3e623e8e16c0e87a9b0`,
buyer opened dispute tx `0x2d30499fe1ee70de5363261f1177f6d51907bf589adaa207d9da2031fc328db2`,
judge 1 ruled RELEASE tx `0xd56925bf8a8bdd551cb20fad6b05ee16e7ae578576da3a1e68ff0e6eb3a9783f`,
buyer appealed (0.1 QOR bond) tx `0xb56ca494a3da0a27eb8d17ffd6f390e594688916936c3f16cd8497344b92e25c`,
judge 2 `ruleAppeal` REFUND (overturn) tx `0x286e713fa874b851084a02817c6b421e9fbdcd4e06f9815f8ad71f89c8ad13ca` (block #11067727)
emitted `JudgeSlashed(judge1, appellant, 0.25 QOR)` + `InvoiceRefunded(#6, 1 QOR)`.
Verified on-chain after: invoice #6 status = 3 (Refunded); judge 1 bond 0.5 → 0.25 QOR;
buyer QorePay balance back to 17.4 QOR.

Second dispute (finalize path, no appeal): invoice #7 (0.9 QOR goods, "mouse") created
tx `0x4332b9058ae2d081362819c1904ba74588f45fc8e380f15587320a12e9737233`, agent paid
tx `0xfaf4afc4ec3ca0389a7aa6a036380a983c271ff44fd71c406517089fd2371ea5`, buyer disputed
tx `0x4a4fd463d4dd1c9e190d6f629450cde0a8db6dfb9e6a524b658c6b3bfe88defe`, judge 1 ruled REFUND
tx `0xc96e7bf22eaf25d88b0dcd4da690d108be3241073ddcb5628057d45a9d88663d` at 04:31:52 UTC.
No appeal was filed, so after the 1h appeal window `finalizeRuling #7`
tx `0x439f442e44c503e52fdadaf9be54b55023576cd865518867211fe104d25fdf19`
(block #11070307, status 1, 05:33 UTC) emitted
`InvoiceRefunded(#7, buyer 0x10A3d231a788050970B3FEF44a3a219e5fD38347, 0.9 QOR)`;
invoice #7 status now 3 (Refunded), verified on-chain.

## 5. Agent limits, revoke, and the Q-Day Survivor drill (leaked-key refusals)

Agent link (re-linked after the revoke test): per-tx 2 QOR, daily 10 QOR, 24h,
tx `0x6d350d31b956cd727d37e0cd4e51c6b3f373018d459cff44e177b096653dd03c`.

| Drill | Tx / result |
|---|---|
| Revoke agent | `0x456105b5dd014cd6f3acbfbc0d3204d48e50e5b5e7fb01a48f57cf85bcb69a8a` — success |
| Invoice #9 (0.5 QOR) created after revoke | `0xabfa6afc8a265758dc2d0af095e9e384417a13f273a3150caa80fe1d08610c81` |
| Revoked agent tries `agentPay #9` | **REVERTED on-chain: "agent revoked"** (sender `0xA15701d236ae666D3169F00eF9d84D2C73F05325`) |
| Non-agent (merchant) tries `agentPay #9` | **REVERTED on-chain: "agent not linked"** |
| High-value invoice #10 (6 QOR goods, "laptop") created | `0x1f3c805a94300a8a37ada794d505dbc4a4a14d24ee5ad6f91e06e1994eff9c16` |
| Buyer pays #10 directly (buyer-direct pay, no caps) | `0xb8be47407c2a9cb3ce012d9f158d0bbc0573dd1eb1dcc04216c94921e6402b08` — Paid |
| Merchant `confirmDelivery #10` with EMPTY PQ sig (6 > 5 QOR threshold) | **REVERTED on-chain: `BadPqcSignature()`** — the classical key alone cannot move 6 QOR |
| Same call with a REAL ML-DSA-87 guardian signature (4627-byte sig, nonce 0, signed over `QorePay:pq:v1‖9800‖QorePay‖10‖"release"‖6 QOR‖0` with the guardian key derived from the deployer mnemonic, verified by the chain's `pqcVerify` precompile `0x…a01`) | `0xe16f5650361f028b1f0bc9211a3b0be814f3241d59699552853db6058e188010` — **success, invoice #10 status = 2 (Released)** |

Guardian key status verified via the `pqcKeyStatus` precompile (`0x…a02`): registered = true,
proven = true, 2592-byte ML-DSA-87 public key on file. This is the Q-Day Survivor drill:
even with the classical (secp256k1) key leaked, any high-value release still needs the
quantum-safe signature — and the empty-signature attempt fails on-chain.

## 6. Breadth modules — swap, NFT, staking, perps/futures

**Swap (QoreSwap AMM, 0.3% fee: 0.2% pool + 0.1% → staking as real QOR).**
Mint 5000 qUSD tx `0xe1594ba29996ae66543d258b581c99293a438d197855ff2774aff737d230e621`;
approve swap tx `0xe974ee405c8711a1cd65edbc2d53fa90baea2c5b91c9a9b1ac4adfb9438e06b5`;
add liquidity 10 QOR + 1000 qUSD tx `0xc67835d482762c605990e10eefee0e8bf924f72e6c33ea408eda50ee2c70f36c`
(pool reserves verified: 10 QOR / 1000 qUSD).
Swap 1 QOR → qUSD tx `0xf90a8f0c3dfdf0d062705a4e219fe4e402399a349f9f618f51e6ddd78e9e3dab`
(block #11067817): out **90.661254767435706568 qUSD**, stakeFee **0.001 QOR** forwarded to staking.
Swap 50 qUSD → QOR tx `0xd557f0f5f8daac595176ea60e4ea92eb3380f4f6badc40340f7c532e43860333`:
out **0.571630135843645305 QOR**, stakeFee 0.05 qUSD (accrued as `pendingUsdFees`).

**Staking (QoreStake — yield ONLY from real protocol fees).**
Deployer staked 2 QOR tx `0x4deb58e2b19cf7ed902fbc77b161c32770147a88b9c184fc6e9b498eb77511b9`.
A second 1 QOR swap tx `0x27e1d171ea288f66ea38b1c6a75ec70c29a64da66a3b644c48851e92a092edfa`
forwarded another 0.001 QOR fee; `sweepUsdFeesToStake` converted the accrued 0.05 qUSD fee
tx `0x8530014068f52976607a0d4da0a136b2026fb221b19498d75f7bf41e6568b9aa`.
`totalFeesReceived` = 0.002652471709030187 QOR; `pendingReward(deployer)` =
0.002652471709030186 QOR; `claim()` tx `0x65ee0b33632397e78078a6607f76e0f20b9482a3bb6d2c76fe0964799272db17`
emitted `RewardClaimed(deployer, 0.002652471709030186 QOR)` — real fee yield, claimed on-chain.

**NFT (QoreNFT + QoreMarket — sale settled through a QorePay invoice).**
Mint NFT #1 to merchant tx `0x4830102b1bccd57bd0cf4ccb3e1c8d33c6547f27b74081184fca307d65b7cf93`;
invoice #8 (1.2 QOR, NFT #1) tx `0xfb1b6cade9574f4f11ba19c3c06862fa1420d8d3b4cfe14316f9508bfb8ee879`;
merchant approved market tx `0xdda8f1aec04cfe5458740ca20c7e1cfdc04a531f364b0a689dec529a00d97bf4`;
list tx `0x1816717808da45273d0dc8a2f2ef7e7ba40fbc870169f23193c91c173f2f6c89`;
agent paid #8 tx `0x219476fe5ae90bcf58d4b128cd5c2d37731f508c815e8ba1142c8c655a517245`;
merchant confirmed tx `0x4d0e179c936af9bf78490a98bb6530e95b7ea0791625c195a734e1c2472a14e2`;
buyer `claimAfterRelease(1)` tx `0x9262755dea8ce2bc2f94dcc94e282210068089c842c47e65a52f37e9b73c1c13`.
Verified on-chain: `ownerOf(1)` = deployer `0x10A3d231a788050970B3FEF44a3a219e5fD38347`.

**Perps / futures (QorePerps, up to 100x, oracle is a deployer-controlled demo feed — see SECURITY.md).**
- Long 10x, margin 0.11 QOR, entry 110: open tx `0xbf29c5f855e331d1328d8c0eb11faa0cce16b011ed1a84b8e762e40dd52ee93c`;
  oracle → 121 tx `0x938005ac66e470879888774398edffad65ff6e5fd3c78b1e1a2839b860de2b61`;
  close tx `0x1c5596b61184d4ddd418c2e33415db436b9819a89d217137eba51b7e7f4de7fc`
  (block #11068090) emitted `PositionClosed(#1, pnl +0.10891089108910891 QOR,
  payout 0.20584158415841584 QOR, closeFee 0.001089108910891089, fundingPaid 0.010891089108910891)`.
  Open fee 0.001089108910891089 QOR was forwarded to staking (`RewardNotified` in the same receipt).
- Agent short 10x for the buyer via `openPositionForAgent` (agent's own 0.11 QOR margin,
  checked against the QorePay link caps): open tx `0xcdf625603293518e48d874b0e35aed3469b05f800d6099868e5a7f8efb8e1f08`;
  oracle → 132.5 (+9.5% vs entry 121) tx `0x1e512e9e8856a7aad335fd5e5e00b604db4919787096fe7bb69ece1a52e1ce0b`;
  merchant liquidated #3 tx `0x10d80dbdcbe42dccb4e92b283e499d4ccf19241eb11d795220823c83f00b47d8`
  (block #11068133) emitted `PositionLiquidated(#3, liquidatorReward 0.00027002700270027 QOR,
  traderPayout 0.005130513051305131 QOR)` — position closed = true.
- Dated future: long 3x, 0.11 QOR, expiry now+300s: open tx `0x599e5693473060e6e4178da82e7f0137bd0abd6dd974cc56bda92dea7c642203`;
  `settleExpired(#2)` after expiry tx `0xb3dec4f66ecde63d468c15ef4bcf3bacb455ac827f86f2f5371ecbbbd7972f4d`
  (block #11068422) emitted `PositionClosed(#2, pnl +0.031269826882987401 QOR,
  payout 0.1373216713495876 QOR)` + `PositionSettled(#2, …)` — closed = true.

## 7. Native-lane agent (chain-enforced authenticator limits)

Native agent linked with authenticator spending rules (per-tx 2 QOR, daily 10 QOR, 24h):
Cosmos tx `058AF2F0C1F5D11FB075EDA435F68A2462ABC7CBC0FA527250D344A3B2BD96B9`.
Native pay 0.5 QOR → merchant (qor1 address): **PAID**,
Cosmos tx `43D59D56E02A2BD9570D682DB17A0D15D7C61FE2734CA0085CE379B4B2329613`.
Native pay 3 QOR → merchant: **REFUSED BY THE CHAIN:
"per-tx limit 2000000uqor exceeded (attempted 3000000): spending limit exceeded"**.
Note: the recipient must be a `qor1…` Cosmos address — an EVM hex address is rejected
with "invalid recipient address" before any cap check (two attempts hit that first).

## 8. Subscriptions (recurring invoices)

Subscription #1 created by merchant: buyer = deployer, 0.4 QOR × 3 periods, 1h interval,
category bills, memo "VPS hosting monthly" — tx `0xaff349624abff7894f96f79fac14d5d0e93d06febcac35f404f016e204e040b2`.
Period-1 invoice minted tx `0xfc1af3f68fd53c658713d3addc87d959b1208ad2c4dc2a0d786d0eb932a59619`
(invoice #11); agent paid #11 tx `0x7ec00de2ec8259c8e761d7ecd8f9045239f82d802fcc84518b61f7b9262a8d48`;
merchant confirmed tx `0xad582ed67396ae8e64d093462a52c58084144bb090d446a67c0312e6a464fc76`.
Period 2 (minted 05:44:59 UTC, after nextDue 05:44:30 UTC): `mintPeriodInvoice(1)`
tx `0x400e24da10f26eb0ed8914510464e1fb93dc344339dc7379de300be1897d41b4`
(block #11070772) → invoice #12; agent paid #12 via NL
`node agent.mjs instruct "pay invoice #12"` tx
`0x78287bd850a3d5a36dcfda9d825f1925df8d55f359b2be886413d6486f42c52d`
(block #11070788, 0.4 QOR); merchant confirmed tx
`0x623eea53215e7581a9b5e92817f365111eaef7d21e30973c875c6f4fcce96b02`
(block #11070795). Invoice #12 status 2 (Released), subscriptionId 1;
subscription #1 now periodsPaid 2/3, nextDue 1796107499 (06:44:59 UTC), active.
Period 3 becomes mintable after nextDue.

Period 3 (2 Dec 2026, final push before the edit window closes): the agent link
had expired (expiry 1796186568, 2 Dec 04:42:48 UTC), so the buyer re-linked the
agent first — per-tx 2 QOR, daily 10 QOR, 24h, category caps bills 1 / goods 2,
tx `0x93e62c303be184a10c3a75f4c8e80bdb12fc6eeb1ed28fae70a3c904f99c08f1`
(block #11147794, `AgentLinked`). Merchant `mintPeriodInvoice(1)` tx
`0xd345bf479c620433931fb33e4acacb6f9a8eb88109b75a751f966d76d9058d7f`
(block #11147806) → invoice #13 (0.4 QOR, bills); agent paid #13 tx
`0xa710bbcfd10233f9ae32e1498c457f67c977a62f6b732ddb380362531cb6cba6`
(block #11147820, `InvoicePaid #13, 0.4 QOR`); merchant `confirmDelivery #13`
(empty PQ sig — 0.4 < 5 QOR threshold) tx
`0x21c7a5048aaafb11f74d18f88a9dcd1c6a2bc595685c74f6d16af612c43ac87d`
(block #11147822) emitted `InvoiceReleased(#13, merchant, 0.4 QOR)`.
Verified on-chain after: invoice #13 status 2 (Released), subscriptionId 1;
subscription #1 periodsPaid **3/3**, active = false (completed); buyer QorePay
balance 9.0 QOR. Every step was simulated before broadcast.

## 9. Hallmark PQ verification

**Independent bytecode verification (done 1 Dec 2026, this machine, no Hallmark code executed).**
QoreChain's explorer has no source verification, so the check was done directly: the runtime
bytecode at each deployed address (via `cast code`, EVM RPC) was compared with the local
Foundry build (`contracts/out/`, solc 0.8.28, optimizer on, 200 runs — `forge test` re-run
1 Dec: 85/85 pass).

| Contract | Address | Result |
|---|---|---|
| QorePay | `0x3C9d8E79464e83C84AbFF84666E76ACf02B020bE` | Code matches except 3 constructor-immutable slots (guardian `0x10A3d231a788050970B3FEF44a3a219e5fD38347`); metadata tail identical |
| QoreUSD | `0x636F33aEdAE8941dCAA5c79F76d0785126F37138` | Code matches except 2 immutable slots (guardian); metadata tail identical |
| QoreSwap | `0x38d4f617b1886A8B409dDEc07D6e3125c64eBD62` | Code matches except 10 immutable slots (QoreUSD / QoreStake / QorePay addresses); metadata tail identical |
| QoreNFT | `0xCFc494A9f8c0040fB4bCb169Bf8FC69A55cA3AD7` | **EXACT MATCH** |
| QoreMarket | `0x8aB11476DeE9ce15d1c5c56EA9b3561455eA0E30` | Code matches except 10 immutable slots (QoreNFT / QorePay addresses); metadata tail identical |
| QoreStake | `0xcd675CA6Bca1430dCAD5F02986c05ACb6D97bCc2` | Code matches except 2 immutable slots (guardian); metadata tail identical |
| QorePerps | `0xAe926359023959884bDCe051dCd22754fcF43E17` | Code matches except 9 immutable slots (QoreStake / QoreOracle / guardian / QorePay addresses); metadata tail identical |
| QoreOracle | `0x965754D107D945D685cf2F1c394E90Dea7988695` | **EXACT MATCH** |

"Code matches except immutable slots" means: every byte is identical except the 20-byte
constructor-immutable slots, which are zero in a plain `forge build` and filled with the
real addresses at deploy time (verified: the on-chain slot values are exactly the deployed
contract/guardian addresses). The metadata hash at the tail of the bytecode is identical
for every contract, which proves the same sources and compiler settings. In Hallmark's
terms this is a **partial match** (executable code + metadata proven; immutables set by
the deployment transaction, verifiable from the deploy txs in §2).

**Post-quantum report (from the same bytecode).** `QorePay.sol` lines 27–28 bind the
precompiles `pqcVerify` (`0x0000000000000000000000000000000000000a01`) and `pqcKeyStatus`
(`0x0000000000000000000000000000000000000a02`); the compiled bytecode contains the calls
(`PUSH2 0x0a01` at offset 10672, `PUSH2 0x0a02` at offset 10513), used by `_pqCheck`
(lines 351/355) for every high-value release. No other contract calls the precompiles.
Live proof: the empty-signature release of invoice #10 reverted with `BadPqcSignature()`
on chain (§5) and the real ML-DSA-87 guardian signature succeeded — the precompile is
exercised by the deployed code, not just referenced.

**Hallmark registry record — pending (needs the live app or an explicit go-ahead).**
The Hallmark repository was cloned for reference but its code failed an execution-risk
check, so no Hallmark code was run, installed, or copied into this repo. The record itself
(one command once approved, or via the web app) needs:
- Build-info: `contracts/out/build-info/0fe325c4526d85ae.json` (already generated)
- Web verify: https://hallmark-jade.vercel.app/verify (upload build-info + address + deploy tx)
- CLI: `npx @agvswira/hallmark verify --address 0x3C9d8E79464e83C84AbFF84666E76ACf02B020bE --build-info contracts/out/build-info/0fe325c4526d85ae.json --tx 0xaa2fe4749e6fb6ec83955ab99ef076cd91ce88ad9ece9675bbd309c926e1a6e9`
  (repeat per contract with its deploy tx from §2; the registry record also needs the
  deployer's ML-DSA-87 claim via QoreX — the deployer key is registered, §1).

## 10. Demo video

`demo/qorepay-demo.mp4` — **2 min 26 s (145.84 s)**, 1280×720 h264 + AAC, 19.9 MB.
Narration: Deepgram TTS (`aura-asteria-en`), script in `demo/demo-narration.txt`.

Scenes (all footage is the real testnet UI + rendered terminal cards showing real
transaction hashes from this file — no mockups, no slides-only content):
1. Title — QorePay, Advanced Track A, ModtDoctor Team.
2. Problem — the live UI (deployed address `0x3C9d…B020bE` on screen).
3. Voice instruction — `node agent.mjs instruct "pay invoice #2"` → parser
   `{"action":"pay","invoiceIds":[2]}` → pay tx
   `0x66b84a53b64ed7f95144c09d27554a150826856f30dd2f20fc201ac31e243c8c`.
4. Escrow — invoice #1 create / agent pay / merchant confirm + release, with
   the three real txs (§3).
5. Q-Day Survivor drill — empty-signature 6 QOR release reverts with
   `BadPqcSignature()`; the real ML-DSA-87 guardian signature releases
   (tx `0xe16f5650361f028b1f0bc9211a3b0be814f3241d59699552853db6058e188010`).
6. Dispute — #6 ruling → appeal → overturn → judge slashed 0.25 QOR (§4).
7. Breadth — swap 1 QOR → 90.661 qUSD, NFT #1 sale + claim, staking fee-yield
   claim, perps 10x close +0.1089 QOR (§6).
8. Evidence card — all 8 contract addresses, 85/85 tests, bytecode match (§9).
9. End card — project, track, team.

Build: `demo/tts.mjs` (Deepgram) → `demo/render-cards.mjs` (Playwright) →
`demo/reshoot-ui.mjs` (live UI at 1280×720) → `demo/assemble.mjs` (ffmpeg
zoompan + crossfades). Reproducible from the scripts in `demo/`.
