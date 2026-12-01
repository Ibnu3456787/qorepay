import { ConnectButton } from "@rainbow-me/rainbowkit";
import {
  QORECHAIN_REST_ENDPOINTS,
  classifyEvmWindowRejection,
  qorechainTestnet,
  evmWindowStatus,
  type EvmWindowRejection,
} from "@qorechain/evm";
import { useQuery } from "@tanstack/react-query";
import { useState } from "react";
import { formatEther } from "viem";
import { useAccount, useBalance, useBlockNumber, useSendTransaction } from "wagmi";
import { QorexStatus, WindowPanel } from "./qorepay/components/ConnectPanel.js";
import { EVM_CHAIN_ID, EXPLORER_URL, FAUCET_URL, QOREPAY_ADDRESS, QOREPAY_DEPLOYED, REST_URL } from "./qorepay/config.js";
import { AgentPage } from "./qorepay/pages/Agent.js";
import { DisputesPage } from "./qorepay/pages/Disputes.js";
import { InvoicesPage } from "./qorepay/pages/Invoices.js";

const REMEDY: Record<EvmWindowRejection, string> = {
  "no-pqc-key": "This account has no registered ML-DSA-87 key. Register one on the native lane first.",
  "no-window": "No EVM authorisation window is open. Open one on the native lane, then retry.",
  exhausted: "The window has run out of blocks, transactions or value. Open a new one.",
  invalid: "The chain refused the window parameters.",
};

/**
 * The REST API of each chain, through the dev server's proxy (vite.config.ts):
 * the public REST endpoints send no CORS headers. Same chains as
 * QORECHAIN_REST_ENDPOINTS.
 */
const REST_PROXY: Record<number, string | undefined> = Object.fromEntries(
  Object.keys(QORECHAIN_REST_ENDPOINTS).map((id) => [
    Number(id),
    Number(id) === qorechainTestnet.id ? "/lcd-testnet" : "/lcd-mainnet",
  ]),
);

/** The account's EVM authorisation window, read over the native-lane REST API. */
function WindowStatus({ address, chainId }: { address: `0x${string}`; chainId: number }) {
  const rest = REST_PROXY[chainId];
  const { data, error, isLoading } = useQuery({
    queryKey: ["evm-window", chainId, address],
    queryFn: () => evmWindowStatus({ rest: rest!, address }),
    enabled: rest !== undefined,
    refetchInterval: 10_000,
  });
  if (!rest) return <p>Unknown network.</p>;
  if (isLoading) return <p>Reading the EVM window...</p>;
  if (error) return <p>Could not read the window: {error.message}</p>;
  if (!data?.found) {
    return <p>EVM window: none. Sending from this account is refused until one is opened.</p>;
  }
  return (
    <p>
      EVM window: {data.live ? "live" : "not usable"} ({data.remainingBlocks.toString()} blocks,{" "}
      {data.remainingTxs.toString()} transactions, {data.remainingValue.toString()} uqor left)
    </p>
  );
}

export function App() {
  const { address, chainId, isConnected } = useAccount();
  const { data: balance } = useBalance({ address });
  const { data: block } = useBlockNumber({ watch: true });
  const send = useSendTransaction();
  const rejection = send.error ? classifyEvmWindowRejection(send.error) : undefined;
  const [tab, setTab] = useState<"invoices" | "disputes" | "agent">("invoices");

  return (
    <main style={{ fontFamily: "system-ui, sans-serif", maxWidth: 860, margin: "2rem auto", padding: "0 1rem" }}>
      <h1>QorePay — quantum-safe AI-agent invoice payments</h1>
      <p>
        QoreChain testnet (<code>qorechain-diana</code>, EVM chain {EVM_CHAIN_ID}) ·{" "}
        <a href={EXPLORER_URL} target="_blank" rel="noreferrer">
          explorer
        </a>{" "}
        ·{" "}
        <a href={REST_URL} target="_blank" rel="noreferrer">
          REST
        </a>{" "}
        · <a href={FAUCET_URL} target="_blank" rel="noreferrer">faucet</a>
      </p>
      <p>
        Contract:{" "}
        {QOREPAY_DEPLOYED ? (
          <code>{QOREPAY_ADDRESS}</code>
        ) : (
          <strong>⚠ not deployed yet — set NEXT_PUBLIC_QOREPAY_ADDRESS in .env</strong>
        )}
      </p>

      <QorexStatus />
      {isConnected && address && <WindowPanel address={address} />}

      <nav style={{ display: "flex", gap: "0.5rem", margin: "1rem 0" }}>
        {(
          [
            ["invoices", "Invoices & escrow"],
            ["disputes", "Disputes"],
            ["agent", "Agent & merchants"],
          ] as const
        ).map(([key, label]) => (
          <button
            key={key}
            type="button"
            onClick={() => setTab(key)}
            style={{ fontWeight: tab === key ? "bold" : "normal", padding: "0.4rem 0.8rem" }}
          >
            {label}
          </button>
        ))}
      </nav>

      {tab === "invoices" && <InvoicesPage />}
      {tab === "disputes" && <DisputesPage />}
      {tab === "agent" && <AgentPage />}

      <hr style={{ margin: "2rem 0" }} />
      <h2>QoreChain starter (scaffold)</h2>
      <p>
        The section below is the untouched <code>create-qorechain-dapp</code> starter: latest block, balance,
        EVM window and a zero-value self-send. QorePay above is built on top of it.
      </p>
      <ConnectButton />
      <p>Latest block: {block?.toString() ?? "..."}</p>

      {isConnected && address && chainId ? (
        <section>
          <p>
            Account <code>{address}</code> on chain {chainId}
          </p>
          <p>Balance: {balance ? `${formatEther(balance.value)} QOR` : "..."}</p>
          <WindowStatus address={address} chainId={chainId} />
          <button type="button" disabled={send.isPending} onClick={() => send.sendTransaction({ to: address, value: 0n })}>
            Send 0 QOR to yourself
          </button>
          {send.data && <p>Sent: {send.data}</p>}
          {send.error && <p>Refused: {rejection ? REMEDY[rejection] : send.error.message}</p>}
        </section>
      ) : (
        <p>Connect a wallet to read your account.</p>
      )}
    </main>
  );
}
