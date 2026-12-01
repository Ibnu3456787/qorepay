// Disputes page: open a dispute, view ruling / appeal state, judge actions.
// Flow in QorePay.sol: openDispute (buyer or merchant, while Paid) → judge
// rule() → 1h appeal window → finalizeRuling() (or appeal() with 0.1 QOR bond
// → ruleAppeal() by a DIFFERENT judge, final; overturning slashes the first
// judge's bond). High-value (>5 QOR) execution needs a guardian ML-DSA-87
// signature — pass "0x" for low-value executions; the guardian flow is a
// post-deploy wiring step (see README).
import { useState } from "react";
import { parseEther } from "viem";
import { useAccount } from "wagmi";
import { QOREPAY_DEPLOYED } from "../config.js";
import { useDispute, useInvoices } from "../hooks.js";
import { formatQor, formatTs, shortAddress, statusLabel } from "../lib.js";
import { NotDeployed, TxResult, useQorePayWrite } from "../components/WritePanel.js";

function DisputeDetail({ invoiceId }: { invoiceId: bigint }) {
  const { data: d } = useDispute(invoiceId);
  if (!d || d.opener === "0x0000000000000000000000000000000000000000") return null;
  return (
    <div style={{ background: "#fff4f4", borderRadius: 6, padding: "0.5rem 0.75rem", marginTop: "0.5rem" }}>
      <p style={{ margin: "0.25rem 0" }}>
        Opened by <code>{shortAddress(d.opener)}</code> — evidence: “{d.evidenceNote || "—"}”
      </p>
      <p style={{ margin: "0.25rem 0" }}>
        First judge: {d.firstJudge === "0x0000000000000000000000000000000000000000" ? "not ruled yet" : shortAddress(d.firstJudge)}
        {d.firstJudge !== "0x0000000000000000000000000000000000000000" && (
          <>
            {" "}— ruling: <strong>{d.firstRulingRelease ? "release to merchant" : "refund buyer"}</strong> at{" "}
            {formatTs(d.rulingAt)} · appeal window ends {formatTs(d.rulingAt + 3600n)}
          </>
        )}
      </p>
      <p style={{ margin: "0.25rem 0" }}>
        Appeal: {d.appealed ? `filed by ${shortAddress(d.appellant)} (bond ${formatQor(d.appealBond)})` : "none"}
        {d.appealJudge !== "0x0000000000000000000000000000000000000000" && (
          <> — appeal judge {shortAddress(d.appealJudge)}</>
        )}
        {" · "}Resolved: {d.resolved ? "yes (final)" : "no"}
      </p>
    </div>
  );
}

export function DisputesPage() {
  const { address } = useAccount();
  const { data: invoices, refresh } = useInvoices();
  const w = useQorePayWrite();
  const [openId, setOpenId] = useState("");
  const [evidence, setEvidence] = useState("");
  const [ruleId, setRuleId] = useState("");
  const [ruleRelease, setRuleRelease] = useState(true);
  const [finalId, setFinalId] = useState("");
  const [appealId, setAppealId] = useState("");

  const disputed = (invoices ?? []).filter((i) => i.status === 4);

  return (
    <section>
      <h2>Disputes</h2>
      {!QOREPAY_DEPLOYED && <NotDeployed />}
      <p>
        Escrow freezes while a dispute is open. A bonded judge rules first; either party has 1 hour to appeal
        with a 0.1 QOR bond; a different judge's appeal ruling is final.
      </p>

      <h3>Open disputes ({disputed.length})</h3>
      {disputed.length === 0 ? (
        <p>No open disputes.</p>
      ) : (
        disputed.map((inv) => (
          <article key={inv.id.toString()} style={{ border: "1px solid #c66", borderRadius: 8, padding: "0.75rem 1rem", marginBottom: "0.75rem" }}>
            <strong>Invoice #{inv.id.toString()}</strong> — {formatQor(inv.amount)} · {statusLabel(inv.status)} ·{" "}
            merchant {shortAddress(inv.merchant)} · buyer {shortAddress(inv.buyer)}
            <DisputeDetail invoiceId={inv.id} />
          </article>
        ))
      )}

      <h3>Open a dispute</h3>
      <form
        onSubmit={async (e) => {
          e.preventDefault();
          await w.send("openDispute", [BigInt(openId), evidence]);
          setTimeout(refresh, 2000);
        }}
        style={{ border: "1px solid #ccc", borderRadius: 8, padding: "0.75rem 1rem", marginBottom: "1rem" }}
      >
        <label>
          Invoice id{" "}
          <input value={openId} onChange={(e) => setOpenId(e.target.value)} inputMode="numeric" size={6} required />
        </label>{" "}
        <label>
          Evidence note{" "}
          <input value={evidence} onChange={(e) => setEvidence(e.target.value)} placeholder="what went wrong" size={50} required />
        </label>{" "}
        <button type="submit" disabled={!QOREPAY_DEPLOYED || w.isPending || !address}>
          Open dispute
        </button>
      </form>

      <h3>Judge actions</h3>
      <p>
        <small>
          Register as a judge first (0.5 QOR bond, returned unless slashed for an overturned ruling). Judges
          cannot rule on invoices they are a party to, and the appeal judge must differ from the first judge.
        </small>
      </p>
      <div style={{ display: "flex", gap: "0.5rem", flexWrap: "wrap", marginBottom: "1rem" }}>
        <button
          type="button"
          disabled={!QOREPAY_DEPLOYED || w.isPending || !address}
          onClick={async () => {
            await w.send("registerJudge", [], parseEther("0.5"));
            setTimeout(refresh, 2000);
          }}
        >
          Register as judge (0.5 QOR bond)
        </button>
      </div>
      <form
        onSubmit={async (e) => {
          e.preventDefault();
          await w.send("rule", [BigInt(ruleId), ruleRelease]);
          setTimeout(refresh, 2000);
        }}
        style={{ border: "1px solid #ccc", borderRadius: 8, padding: "0.75rem 1rem", marginBottom: "1rem" }}
      >
        <h4 style={{ margin: "0 0 0.5rem" }}>First ruling</h4>
        <label>
          Invoice id{" "}
          <input value={ruleId} onChange={(e) => setRuleId(e.target.value)} inputMode="numeric" size={6} required />
        </label>{" "}
        <label>
          <input type="radio" checked={ruleRelease} onChange={() => setRuleRelease(true)} /> Release to merchant
        </label>{" "}
        <label>
          <input type="radio" checked={!ruleRelease} onChange={() => setRuleRelease(false)} /> Refund buyer
        </label>{" "}
        <button type="submit" disabled={!QOREPAY_DEPLOYED || w.isPending || !address}>
          Rule
        </button>
      </form>
      <form
        onSubmit={async (e) => {
          e.preventDefault();
          await w.send("finalizeRuling", [BigInt(finalId), "0x"]);
          setTimeout(refresh, 2000);
        }}
        style={{ border: "1px solid #ccc", borderRadius: 8, padding: "0.75rem 1rem", marginBottom: "1rem" }}
      >
        <h4 style={{ margin: "0 0 0.5rem" }}>Finalize ruling (after the 1h appeal window, no appeal filed)</h4>
        <label>
          Invoice id{" "}
          <input value={finalId} onChange={(e) => setFinalId(e.target.value)} inputMode="numeric" size={6} required />
        </label>{" "}
        <button type="submit" disabled={!QOREPAY_DEPLOYED || w.isPending || !address}>
          Finalize ruling
        </button>
      </form>
      <form
        onSubmit={async (e) => {
          e.preventDefault();
          await w.send("appeal", [BigInt(appealId)], parseEther("0.1"));
          setTimeout(refresh, 2000);
        }}
        style={{ border: "1px solid #ccc", borderRadius: 8, padding: "0.75rem 1rem", marginBottom: "1rem" }}
      >
        <h4 style={{ margin: "0 0 0.5rem" }}>Appeal (either party, within 1h of the first ruling, 0.1 QOR bond)</h4>
        <label>
          Invoice id{" "}
          <input value={appealId} onChange={(e) => setAppealId(e.target.value)} inputMode="numeric" size={6} required />
        </label>{" "}
        <button type="submit" disabled={!QOREPAY_DEPLOYED || w.isPending || !address}>
          Appeal
        </button>
        <p style={{ margin: "0.5rem 0 0" }}>
          <small>
            After an appeal is filed, a <em>different</em> bonded judge calls <code>ruleAppeal(invoiceId, release, sig)</code>{" "}
            — final. Use the contract directly (or the agent CLI) for the appeal ruling until the form lands;
            the first ruling is overturned → half the first judge's bond goes to the appellant.
          </small>
        </p>
      </form>
      <TxResult w={w} />
      <button type="button" onClick={refresh}>
        Refresh
      </button>
    </section>
  );
}
