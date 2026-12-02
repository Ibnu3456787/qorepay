// Invoices page: list + escrow status, create (merchant), pay (buyer/agent),
// deposit/withdraw buyer funds, release / auto-release / mark expired.
import { useState } from "react";
import { parseEther } from "viem";
import { useAccount } from "wagmi";
import { QOREPAY_DEPLOYED } from "../config.js";
import { useBuyerBalance, useInvoices, type Invoice } from "../hooks.js";
import { bytes32ToCategory, categoryToBytes32, formatQor, formatTs, shortAddress, statusLabel } from "../lib.js";
import { NotDeployed, TxResult, useQorePayWrite } from "../components/WritePanel.js";

function InvoiceCard({ inv, refresh }: { inv: Invoice; refresh: () => void }) {
  const { address } = useAccount();
  const w = useQorePayWrite();
  const isMerchant = address?.toLowerCase() === inv.merchant.toLowerCase();
  const isBuyer = address?.toLowerCase() === inv.buyer.toLowerCase();
  const nowSec = Math.floor(Date.now() / 1000);
  const canAutoRelease = inv.status === 1 && nowSec >= Number(inv.autoReleaseAt);

  async function act(fn: string, args: unknown[], value?: bigint) {
    await w.send(fn, args, value);
    setTimeout(refresh, 2000);
  }

  return (
    <article style={{ border: "1px solid #ccc", borderRadius: 8, padding: "0.75rem 1rem", marginBottom: "0.75rem" }}>
      <h3 style={{ margin: "0 0 0.25rem" }}>
        Invoice #{inv.id.toString()} — {formatQor(inv.amount)}{" "}
        <span style={{ fontWeight: "normal", fontSize: "0.9rem" }}>({statusLabel(inv.status)})</span>
      </h3>
      <p style={{ margin: "0.25rem 0" }}>
        Merchant <code>{shortAddress(inv.merchant)}</code> → Buyer <code>{shortAddress(inv.buyer)}</code>
        <br />
        Category: {bytes32ToCategory(inv.category)} · Memo: {inv.memo || "—"}
        <br />
        Expiry: {formatTs(inv.expiry)} · Paid: {inv.paidAt ? formatTs(inv.paidAt) : "—"} · Auto-release:{" "}
        {inv.autoReleaseAt ? formatTs(inv.autoReleaseAt) : "—"}
        {inv.subscriptionId > 0n && (
          <>
            <br />
            Subscription #{inv.subscriptionId.toString()}
          </>
        )}
      </p>
      <p style={{ margin: "0.25rem 0" }}>
        <strong>Escrow:</strong>{" "}
        {inv.status === 0
          ? "Not funded yet — awaiting payment."
          : inv.status === 1
            ? `Holding ${formatQor(inv.amount)} until delivery is confirmed${canAutoRelease ? " — auto-release is now available" : ""}.`
            : inv.status === 2
              ? `Released to merchant.`
              : inv.status === 3
                ? "Refunded to buyer."
                : inv.status === 4
                  ? "Frozen — dispute open (see Disputes tab)."
                  : "Expired unpaid."}
      </p>
      <div style={{ display: "flex", gap: "0.5rem", flexWrap: "wrap" }}>
        {inv.status === 0 && (
          <button type="button" disabled={!QOREPAY_DEPLOYED || w.isPending} onClick={() => act("agentPay", [inv.id])}>
            Pay invoice (buyer or linked agent)
          </button>
        )}
        {inv.status === 1 && isMerchant && (
          <button
            type="button"
            disabled={!QOREPAY_DEPLOYED || w.isPending}
            onClick={() => act("confirmDelivery", [inv.id, "0x"])}
            title="High-value (>5 QOR) releases need a guardian ML-DSA-87 signature; pass it here instead of 0x once the guardian flow is wired."
          >
            Confirm delivery — release escrow
          </button>
        )}
        {inv.status === 1 && canAutoRelease && (
          <button type="button" disabled={!QOREPAY_DEPLOYED || w.isPending} onClick={() => act("claimRelease", [inv.id, "0x"])}>
            Claim auto-release
          </button>
        )}
        {inv.status === 0 && nowSec > Number(inv.expiry) && (
          <button type="button" disabled={!QOREPAY_DEPLOYED || w.isPending} onClick={() => act("markExpired", [inv.id])}>
            Mark expired
          </button>
        )}
      </div>
      <TxResult w={w} />
    </article>
  );
}

function CreateInvoiceForm({ refresh }: { refresh: () => void }) {
  const { address } = useAccount();
  const w = useQorePayWrite();
  const [buyer, setBuyer] = useState("");
  const [amount, setAmount] = useState("1");
  const [expiryHours, setExpiryHours] = useState("24");
  const [category, setCategory] = useState("bills");
  const [memo, setMemo] = useState("");
  return (
    <form
      onSubmit={async (e) => {
        e.preventDefault();
        const expiry = BigInt(Math.floor(Date.now() / 1000) + Number(expiryHours) * 3600);
        await w.send("createInvoice", [
          buyer as `0x${string}`,
          parseEther(amount || "0"),
          expiry,
          categoryToBytes32(category),
          memo,
        ]);
        setTimeout(refresh, 2000);
      }}
      style={{ border: "1px solid #ccc", borderRadius: 8, padding: "0.75rem 1rem", marginBottom: "1rem" }}
    >
      <h3 style={{ marginTop: 0 }}>Create invoice (merchant — you must be a registered merchant)</h3>
      <p style={{ marginTop: 0 }}>
        <small>Your address: <code>{address ?? "not connected"}</code></small>
      </p>
      <label>
        Buyer address{" "}
        <input value={buyer} onChange={(e) => setBuyer(e.target.value)} placeholder="0x…" size={44} required />
      </label>
      <br />
      <label>
        Amount (QOR){" "}
        <input value={amount} onChange={(e) => setAmount(e.target.value)} inputMode="decimal" size={8} required />
      </label>{" "}
      <label>
        Expiry (hours from now){" "}
        <input value={expiryHours} onChange={(e) => setExpiryHours(e.target.value)} inputMode="numeric" size={5} required />
      </label>{" "}
      <label>
        Category{" "}
        <input value={category} onChange={(e) => setCategory(e.target.value)} size={10} required />
      </label>
      <br />
      <label>
        Memo{" "}
        <input value={memo} onChange={(e) => setMemo(e.target.value)} placeholder="e.g. November hosting bill" size={44} />
      </label>
      <br />
      <button type="submit" disabled={!QOREPAY_DEPLOYED || w.isPending || !address}>
        Create invoice
      </button>
      <TxResult w={w} label="Invoice created" />
    </form>
  );
}

function FundsPanel() {
  const { address } = useAccount();
  const w = useQorePayWrite();
  const { data: bal, refetch } = useBuyerBalance(address);
  const [amount, setAmount] = useState("1");
  return (
    <section style={{ border: "1px solid #ccc", borderRadius: 8, padding: "0.75rem 1rem", marginBottom: "1rem" }}>
      <h3 style={{ marginTop: 0 }}>Buyer funds</h3>
      <p style={{ margin: "0.25rem 0" }}>
        Deposited balance: <strong>{bal !== undefined ? formatQor(bal) : "…"}</strong> — agent payments draw from
        this balance; unspent funds can be withdrawn any time.
      </p>
      <label>
        Amount (QOR){" "}
        <input value={amount} onChange={(e) => setAmount(e.target.value)} inputMode="decimal" size={8} />
      </label>{" "}
      <button
        type="button"
        disabled={!QOREPAY_DEPLOYED || w.isPending || !address}
        onClick={async () => {
          await w.send("deposit", [], parseEther(amount || "0"));
          setTimeout(() => refetch(), 2000);
        }}
      >
        Deposit
      </button>{" "}
      <button
        type="button"
        disabled={!QOREPAY_DEPLOYED || w.isPending || !address}
        onClick={async () => {
          await w.send("withdrawFunds", [parseEther(amount || "0")]);
          setTimeout(() => refetch(), 2000);
        }}
      >
        Withdraw
      </button>
      <TxResult w={w} />
    </section>
  );
}

export function InvoicesPage() {
  const { data: invoices, isLoading, error, refresh } = useInvoices();
  return (
    <section>
      <h2>Invoices &amp; escrow</h2>
      {!QOREPAY_DEPLOYED && <NotDeployed />}
      <FundsPanel />
      <CreateInvoiceForm refresh={refresh} />
      <button type="button" onClick={refresh}>
        Refresh list
      </button>
      {isLoading ? (
        <p>Loading invoices…</p>
      ) : error ? (
        <p>Could not read invoices from chain 9800: {error.message}</p>
      ) : !invoices || invoices.length === 0 ? (
        <p>{QOREPAY_DEPLOYED ? "No invoices yet." : "No invoices — contract not deployed yet."}</p>
      ) : (
        invoices.map((inv) => <InvoiceCard key={inv.id.toString()} inv={inv} refresh={refresh} />)
      )}
    </section>
  );
}
