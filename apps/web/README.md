# QoreChain viem + wagmi starter

A Vite + React dApp for the QoreChain EVM built on [wagmi](https://wagmi.sh)
and [RainbowKit](https://rainbowkit.com), with the QoreX wallet
(`@qorechain/qorex-rainbowkit`) and the chain definitions from
`@qorechain/evm`.

It connects a wallet, shows the latest block, the account's QOR balance and its
EVM authorisation window, and sends a zero-value transaction to itself so you
can see how the chain answers.

## Run

```sh
pnpm install
pnpm dev        # http://localhost:5173
pnpm build      # type-check and build for production
```

The EVM window panel reads the chain's REST API, which sends no CORS headers, so
the dev and preview servers forward `/lcd-testnet` and `/lcd-mainnet` to it
(`vite.config.ts`). For production, serve the app behind a proxy that does the
same.

## Networks

`src/wagmi.ts` lists both QoreChain EVM chains, testnet first:

| Chain | Id | RPC |
| --- | --- | --- |
| `qorechainTestnet` | 9800 | `https://evm-testnet.qore.host` |
| `qorechain` | 9801 | `https://evm.qore.host` |

## Wallets

- **QoreX** (`qorexWallet`): found through EIP-6963. It answers
  `eth_chainId`, `eth_accounts`, `eth_requestAccounts` and
  `wallet_switchEthereumChain` today; its EVM signing methods are not
  available yet, so use it to connect and read.
- **Injected** (`injectedWallet`): any browser wallet that exposes an EIP-1193
  provider, for signing.

Neither uses WalletConnect. To add a WalletConnect-based wallet, set
`VITE_WALLETCONNECT_PROJECT_ID` in `.env`.

## Sending: the EVM authorisation window

QoreChain admits an EVM transaction only when the sender has a registered
**ML-DSA-87** key and a live **EVM authorisation window**. Both are set up on
QoreChain's native lane with the post-quantum key, so a browser wallet's
secp256k1 key can never authorise spending on its own.

The app reads the window with `evmWindowStatus` from `@qorechain/evm`. When a
send is refused, `classifyEvmWindowRejection(error)` tells you why:

| Result | Meaning |
| --- | --- |
| `no-pqc-key` | the account has no ML-DSA-87 key registered |
| `no-window` | no window is open |
| `exhausted` | the window ran out of blocks, transactions or value |
| `invalid` | the window parameters were refused |

Open the window from a wallet or tool that holds the account's post-quantum
key (for example the `pnpm window open` helper in the `foundry` and `hardhat`
templates), then send. Opening a window advances the account's nonce.

---

# QorePay (built on top of this scaffold)

QorePay — quantum-safe AI-agent invoice payments on the QoreChain testnet
(`qorechain-diana`, EVM chain 9800). Part of the QorePay entry for the QoreChain
"Build Before Q-Day" hackathon, Track Advanced A (agents).

## Scaffold provenance (for the jurors)

- **Folder:** `apps/web` (inside the `qorepay` repo)
- **Scaffold command used:**
  ```sh
  npx -y create-qorechain-dapp@0.14.0 web -t viem-wagmi --network testnet --package-manager npm --yes
  ```
  run from `apps/` — `create-qorechain-dapp` 0.14.0, template `viem-wagmi`
  (Vite + React + wagmi + RainbowKit, QoreX wallet via
  `@qorechain/qorex-rainbowkit`, chain definitions from `@qorechain/evm`).
  Command resolved from `npx create-qorechain-dapp --help` and the
  dApp integration guide at `docs.qorechain.io/qorex/dapp-integration/`.
- **Structure kept intact:** the generated `src/App.tsx`, `src/main.tsx`,
  `src/wagmi.ts`, `vite.config.ts`, `package.json`, `index.html` and
  `README.md` (above) are the scaffold's own; QorePay lives in the added
  `src/qorepay/` tree (`config.ts`, `abi.ts`, `hooks.ts`, `lib.ts`, `pq.tsx`,
  `components/`, `pages/`) and is mounted from `App.tsx` below the scaffold's
  own starter section, which is preserved on the page. The only scaffold-file
  edits are: `App.tsx` (mounts the QorePay tabs), `index.html` (page title),
  `vite.config.ts` (one line: `envPrefix` so `NEXT_PUBLIC_QOREPAY_ADDRESS`
  is readable in Vite), and `.env.example` (contract address placeholder).

## What the app does

- **Connect QoreX** (`src/qorepay/components/ConnectPanel.tsx`): detects QoreX
  by EIP-6963 (`rdns: network.qore.qorex`) and by `window.qorex`, shows the
  account's EVM authorisation window, warns on any chain other than 9800.
  QoreX connects/reads; signing goes through an injected EIP-1193 wallet
  until QoreX EVM signing lands (see scaffold README above).
- **Invoices** (`src/qorepay/pages/Invoices.tsx`): list invoices read from the
  QorePay contract (newest first), escrow status per invoice
  (Pending / Paid-in-escrow / Released / Refunded / Disputed / Expired),
  create-invoice form (merchant), pay via `agentPay` (buyer directly, or a
  linked agent under its on-chain caps), deposit/withdraw buyer funds,
  `confirmDelivery` / `claimRelease` / `markExpired`.
- **Disputes** (`src/qorepay/pages/Disputes.tsx`): open disputes with an
  evidence note, view ruling / appeal state, register as a bonded judge
  (0.5 QOR), first ruling, finalize after the 1h appeal window, appeal with
  the 0.1 QOR bond.
- **Agent & merchants** (`src/qorepay/pages/Agent.tsx`): the linked agent's
  on-chain rules — per-tx cap, daily cap, spent today, expiry, revoked —
  plus link/revoke with per-category caps, and the merchant directory with
  reputation (completed invoices, disputes lost).
- **PQ badge** (`src/qorepay/pq.tsx`): every transaction shown carries its
  hybrid-verified status. Native-lane txs are checked against the REST
  endpoint (`https://api-testnet.qore.host`) for the `pqc_hybrid_verify`
  event; EVM-lane txs are labelled honestly as classical / `evm_lane`
  (EVM txs carry no ML-DSA-87 signature by design — protection is the EVM
  window + the contract's `pqcVerify` checks) with the
  `qore-cli pq status <hash>` command to verify.

## Configuration

```sh
cp .env.example .env   # then edit:
# NEXT_PUBLIC_QOREPAY_ADDRESS — deployed QorePay address on diana (EVM 9800).
# Zero address (default) = "not deployed yet": the app shows a banner, reads
# return empty lists, and all write buttons are disabled.
```

- EVM JSON-RPC: `https://evm-testnet.qore.host`
- REST: `https://api-testnet.qore.host` (reached via the dev-server proxy as
  `/lcd-testnet`, as in the scaffold)
- Explorer: `https://explore.qore.network`
- Contract ABI: `src/qorepay/abi.ts`, generated from the Foundry build output
  (`contracts/out/QorePay.sol/QorePay.json`); regenerate with
  `python3 scripts/extract-abi.py` after `forge build` in `contracts/`.

## Run

```sh
npm install
npm run dev     # http://localhost:5173
npm run build   # type-check + production build
```

Testnet only. No mainnet, no keys or secrets in the repo (`.env` is gitignored),
no paid APIs, no X-login dependency.

## Still placeholder (pending contract deployment)

- The contract address is the zero-address placeholder; every page shows the
  "not deployed yet" banner until `NEXT_PUBLIC_QOREPAY_ADDRESS` is set.
- High-value (>5 QOR) release / dispute execution needs a guardian ML-DSA-87
  signature (`confirmDelivery`, `claimRelease`, `finalizeRuling`,
  `ruleAppeal`): the UI currently passes `0x` (correct for low-value
  executions) and the guardian-signing flow is a post-deploy wiring step.
- The appeal ruling form (`ruleAppeal`, must be a *different* judge) is not
  yet a form — it is documented on the Disputes page and available via the
  contract / agent CLI until added.
- `qore-cli pq status` verification for native-lane txs is shown as guidance;
  the in-app REST check runs only for native-lane hashes.
