// PQ badge: every transaction shown in QorePay carries its hybrid-verified
// status, honestly labelled per lane.
//
// - Native-lane txs: the chain emits a `pqc_hybrid_verify` event; we query the
//   testnet REST endpoint for the tx and look for that event.
// - EVM-lane txs: they carry NO ML-DSA-87 signature by design
//   (`qore-cli pq status <hash>` reports `tier: classical, reason: evm_lane`).
//   Protection on the EVM lane is the EVM authorisation window plus the
//   contract's own `pqcVerify` checks — the badge says exactly that instead
//   of claiming a hybrid signature that does not exist.
import { useQuery } from "@tanstack/react-query";
import { REST_URL, explorerTxUrl } from "./config.js";

export type PqTier = "pqc" | "classical" | "unknown";

export interface PqVerification {
  tier: PqTier;
  verified: boolean;
  detail: string;
  /** The CLI command that gives the authoritative answer. */
  cliHint: string;
}

const EVM_DETAIL =
  "EVM-lane tx: classical signature only (tier: classical, reason: evm_lane). " +
  "No ML-DSA-87 signature is attached to EVM txs by design; protection is the " +
  "EVM authorisation window + the contract's on-chain pqcVerify checks.";

export async function verifyTx(hash: string, lane: "evm" | "native"): Promise<PqVerification> {
  const cliHint = `qore-cli pq status ${hash}`;
  if (lane === "evm") {
    return { tier: "classical", verified: false, detail: EVM_DETAIL, cliHint };
  }
  try {
    const res = await fetch(`${REST_URL}/cosmos/tx/v1beta1/txs/${hash}`);
    if (!res.ok) throw new Error(`REST ${res.status}`);
    const json = (await res.json()) as {
      tx_response?: { logs?: Array<{ events?: Array<{ type?: string }> }> };
    };
    const events = (json.tx_response?.logs ?? []).flatMap((l) => l.events ?? []);
    const hybrid = events.some((e) => (e.type ?? "").includes("pqc_hybrid_verify"));
    return hybrid
      ? {
          tier: "pqc",
          verified: true,
          detail: "Native-lane tx: pqc_hybrid_verify event found — hybrid ML-DSA-87 verified.",
          cliHint,
        }
      : {
          tier: "unknown",
          verified: false,
          detail: "No pqc_hybrid_verify event found in this tx's logs.",
          cliHint,
        };
  } catch (err) {
    return {
      tier: "unknown",
      verified: false,
      detail: `Could not verify from the browser (${err instanceof Error ? err.message : "fetch failed"}). Verify with the CLI below.`,
      cliHint,
    };
  }
}

export function PqBadge({ hash, lane = "evm" }: { hash: string; lane?: "evm" | "native" }) {
  const { data, isLoading } = useQuery({
    queryKey: ["pq-verify", lane, hash],
    queryFn: () => verifyTx(hash, lane),
    staleTime: 60_000,
  });
  const v = data;
  const label = isLoading
    ? "Checking PQ status…"
    : v?.tier === "pqc"
      ? "◆ PQ hybrid-verified"
      : v?.tier === "classical"
        ? "◇ Classical / EVM lane"
        : "◇ PQ status unknown";
  return (
    <span
      title={v?.detail ?? ""}
      style={{
        display: "inline-block",
        border: "1px solid #888",
        borderRadius: 999,
        padding: "0.1rem 0.6rem",
        fontSize: "0.85rem",
        background: v?.tier === "pqc" ? "#e6f7e6" : "#f5f5f5",
      }}
    >
      {label}{" "}
      <a href={explorerTxUrl(hash)} target="_blank" rel="noreferrer">
        {hash.slice(0, 10)}…{hash.slice(-6)}
      </a>
      {v && (
        <>
          <br />
          <small>
            {v.detail} <code>{v.cliHint}</code>
          </small>
        </>
      )}
    </span>
  );
}
