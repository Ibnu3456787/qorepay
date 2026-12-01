// Shared write helper: one hook for every QorePay contract write, plus a
// result box that shows the tx hash with its PQ badge (EVM lane = classical).
import { useState } from "react";
import { useWaitForTransactionReceipt, useWriteContract } from "wagmi";
import { QOREPAY_ABI } from "../abi.js";
import { QOREPAY_ADDRESS, QOREPAY_DEPLOYED } from "../config.js";
import { PqBadge } from "../pq.js";

export function useQorePayWrite() {
  const [hash, setHash] = useState<`0x${string}` | undefined>(undefined);
  const write = useWriteContract();
  const receipt = useWaitForTransactionReceipt({ hash });

  async function send(
    functionName: string,
    args: unknown[],
    value?: bigint,
  ): Promise<`0x${string}` | undefined> {
    if (!QOREPAY_DEPLOYED) return undefined;
    setHash(undefined);
    const h = await write.writeContractAsync({
      address: QOREPAY_ADDRESS,
      abi: QOREPAY_ABI,
      functionName: functionName as never,
      args: args as never,
      ...(value !== undefined ? { value } : {}),
    });
    setHash(h);
    return h;
  }

  return { send, hash, receipt, isPending: write.isPending, error: write.error, reset: () => setHash(undefined) };
}

export type WriteHandle = ReturnType<typeof useQorePayWrite>;

export function TxResult({ w, label }: { w: WriteHandle; label?: string }) {
  if (!w.hash && !w.error) return null;
  return (
    <div style={{ border: "1px solid #ccc", borderRadius: 8, padding: "0.5rem 0.75rem", marginTop: "0.5rem" }}>
      {w.hash && (
        <>
          <p style={{ margin: "0.25rem 0" }}>
            {label ?? "Transaction sent"} —{" "}
            {w.receipt.isSuccess ? "confirmed ✅" : w.receipt.isLoading ? "waiting for confirmation…" : "sent"}
          </p>
          <PqBadge hash={w.hash} lane="evm" />
        </>
      )}
      {w.error && (
        <p style={{ color: "#a00", margin: "0.25rem 0" }}>
          Refused / failed: {w.error.message.slice(0, 300)}
          <br />
          <small>
            If this mentions the EVM window, check the window panel above: the sender needs a registered
            ML-DSA-87 key and a live EVM authorisation window (opened on the native lane).
          </small>
        </p>
      )}
    </div>
  );
}

/** Shown in place of write forms while the contract is not deployed yet. */
export function NotDeployed() {
  return (
    <p style={{ border: "2px dashed #c90", borderRadius: 8, padding: "0.75rem 1rem", background: "#fff8e1" }}>
      <strong>⚠ QorePay contract not deployed yet.</strong> Set{" "}
      <code>NEXT_PUBLIC_QOREPAY_ADDRESS</code> in <code>.env</code> to the deployed QorePay address on
      qorechain-diana (EVM chain 9800) and restart the dev server. Reads below show an empty list until
      then; write buttons are disabled.
    </p>
  );
}
