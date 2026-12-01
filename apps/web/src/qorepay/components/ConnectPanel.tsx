// QoreX connection panel: detects QoreX by EIP-6963 (rdns
// `network.qore.qorex`) and by `window.qorex`, per the QoreX dApp
// integration guide (docs.qorechain.io/qorex/dapp-integration/). QoreX never
// sets `window.keplr` and never overwrites `window.ethereum` — so we select
// it by its EIP-6963 name, never by `window.ethereum`.
//
// Honest status note (from the scaffold README): the QoreX wallet answers
// eth_chainId / eth_accounts / eth_requestAccounts / wallet_switchEthereumChain
// today; its EVM signing methods are not available yet, so QoreX is used to
// connect and read, and signing goes through an injected EIP-1193 wallet
// until QoreX EVM signing lands. The RainbowKit ConnectButton below lists
// QoreX first (scaffold `src/wagmi.ts`).
import { useEffect, useState } from "react";
import { ConnectButton } from "@rainbow-me/rainbowkit";
import { evmWindowStatus, qorechainTestnet } from "@qorechain/evm";
import { useQuery } from "@tanstack/react-query";
import { useAccount } from "wagmi";
import { EVM_CHAIN_ID } from "../config.js";

interface ProviderDetail {
  info: { uuid: string; name: string; icon: string; rdns: string };
  provider: unknown;
}

declare global {
  interface Window {
    qorex?: { native?: unknown; evm?: unknown; svm?: unknown };
  }
}

const QOREX_RDNS = "network.qore.qorex";

export function QorexStatus() {
  const [announced, setAnnounced] = useState<ProviderDetail[]>([]);
  const [hasWindowQorex, setHasWindowQorex] = useState(false);

  useEffect(() => {
    const onAnnounce = (e: Event) => {
      const detail = (e as CustomEvent<ProviderDetail>).detail;
      setAnnounced((prev) =>
        prev.some((p) => p.info.uuid === detail.info.uuid) ? prev : [...prev, detail],
      );
    };
    window.addEventListener("eip6963:announceProvider", onAnnounce);
    window.dispatchEvent(new Event("eip6963:requestProvider"));
    setHasWindowQorex(Boolean(window.qorex));
    const t = setTimeout(() => setHasWindowQorex(Boolean(window.qorex)), 1500);
    return () => {
      window.removeEventListener("eip6963:announceProvider", onAnnounce);
      clearTimeout(t);
    };
  }, []);

  const qorex = announced.find((p) => p.info.rdns === QOREX_RDNS);
  return (
    <div style={{ border: "1px solid #ccc", borderRadius: 8, padding: "0.75rem 1rem", marginBottom: "1rem" }}>
      <h3 style={{ margin: "0 0 0.5rem" }}>Connect QoreX wallet</h3>
      <p style={{ margin: "0.25rem 0" }}>
        EIP-6963:{" "}
        {qorex ? (
          <>
            ✅ QoreX announced (<code>{qorex.info.rdns}</code> — {qorex.info.name})
          </>
        ) : announced.length > 0 ? (
          <>wallets announced ({announced.map((p) => p.info.rdns).join(", ")}), QoreX not among them yet</>
        ) : (
          <>no EIP-6963 wallets announced yet — install/enable QoreX and reload</>
        )}
      </p>
      <p style={{ margin: "0.25rem 0" }}>
        <code>window.qorex</code>: {hasWindowQorex ? "✅ present" : "not detected"}
        {hasWindowQorex && window.qorex?.evm ? " (EVM provider present)" : ""}
      </p>
      <p style={{ margin: "0.25rem 0" }}>
        <small>
          Testnet only: QoreX app → Settings → “Use testnet (developers)”; extension → tap the version 7
          times → “Switch to testnet (diana)”, then add an Ethereum account (coin 60) for the EVM lane.
        </small>
      </p>
      <ConnectButton />
      <ChainCheck />
    </div>
  );
}

function ChainCheck() {
  const { chainId, isConnected } = useAccount();
  if (!isConnected) return null;
  if (chainId === EVM_CHAIN_ID) {
    return <p>✅ On QoreChain testnet (EVM chain {EVM_CHAIN_ID}, qorechain-diana).</p>;
  }
  return (
    <p style={{ color: "#a00" }}>
      ⚠ Wrong chain ({chainId}) — this app is testnet-only. Switch to QoreChain testnet, EVM chain{" "}
      {EVM_CHAIN_ID}.
    </p>
  );
}

/** The account's EVM authorisation window (native-lane REST, via the dev proxy). */
export function WindowPanel({ address }: { address: `0x${string}` }) {
  const { data, error, isLoading } = useQuery({
    queryKey: ["evm-window-qorepay", address],
    queryFn: () => evmWindowStatus({ rest: "/lcd-testnet", address }),
    refetchInterval: 10_000,
  });
  if (isLoading) return <p>Reading the EVM window…</p>;
  if (error) return <p>Could not read the window: {error.message}</p>;
  if (!data?.found) {
    return (
      <p>
        EVM window: <strong>none</strong> — sending from this account is refused until a window is opened on
        the native lane (needs a registered ML-DSA-87 key). Open one with the <code>window open</code>{" "}
        helper, then retry.
      </p>
    );
  }
  return (
    <p>
      EVM window: {data.live ? "live ✅" : "not usable"} ({data.remainingBlocks.toString()} blocks,{" "}
      {data.remainingTxs.toString()} transactions, {data.remainingValue.toString()} uqor left)
    </p>
  );
}

export { qorechainTestnet };
