import { requireAdmin, json, preflight, cleanText } from "../_shared/http.ts";

Deno.serve(async (req) => {
  const options = preflight(req); if (options) return options;
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  const admin = await requireAdmin(req);
  if (!admin) return json({ error: "Administrator access required" }, 403);
  let body: Record<string, unknown>;
  try { body = await req.json(); } catch { return json({ error: "Invalid JSON body" }, 400); }
  const entryId = cleanText(body.commission_entry_id, 60);
  const action = cleanText(body.action, 20);
  const payoutReference = cleanText(body.payout_reference, 100);
  const allowed: Record<string,string> = { approve: "approved_unpaid", reapprove: "approved_unpaid", reject: "rejected", pay: "paid" };
  if (!entryId || !(action in allowed) || (action === "pay" && !payoutReference)) {
    return json({ error: "Choose approve, reapprove, reject or pay. A payout reference is required for payment." }, 400);
  }
  const { data: current, error: readError } = await admin.db.from("commission_entries")
    .select("id,status").eq("id", entryId).maybeSingle();
  if (readError || !current) return json({ error: "Commission entry not found" }, 404);
  const next = allowed[action];
  const valid = action === "approve" || action === "reject"
    ? current.status === "pending_review"
    : action === "reapprove"
      ? current.status === "adjusted"
      : current.status === "approved_unpaid";
  if (!valid) return json({ error: "This commission entry cannot make that transition" }, 409);
  const patch: Record<string, unknown> = { status: next };
  if (action === "approve" || action === "reapprove") { patch.approved_by = admin.user.id; patch.approved_at = new Date().toISOString(); }
  if (action === "pay") { patch.paid_at = new Date().toISOString(); patch.payout_reference = payoutReference; }
  const { data, error } = await admin.db.from("commission_entries").update(patch)
    .eq("id", entryId).eq("status", current.status)
    .select("id,status,amount,currency,paid_at,payout_reference").maybeSingle();
  if (error || !data) return json({ error: "Commission status changed concurrently. Refresh and retry." }, 409);
  return json({ commission: data });
});
