import { requireAdmin, json, preflight, cleanText } from "../_shared/http.ts";

Deno.serve(async (req) => {
  const options = preflight(req); if (options) return options;
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  const admin = await requireAdmin(req);
  if (!admin) return json({ error: "Administrator access required" }, 403);
  let body: Record<string, unknown>;
  try { body = await req.json(); } catch { return json({ error: "Invalid JSON body" }, 400); }
  const entryId = cleanText(body.commission_entry_id, 60);
  const delta = Number(body.amount_delta);
  const reason = cleanText(body.reason, 500);
  if (!entryId || !Number.isFinite(delta) || delta === 0 || Math.abs(delta) > 100000000 || reason.length < 5) {
    return json({ error: "Provide a valid commission entry, non-zero adjustment and clear reason" }, 400);
  }
  const { data, error } = await admin.db.rpc("adjust_partner_commission", {
    p_commission_entry_id: entryId,
    p_admin_id: admin.user.id,
    p_amount_delta: delta,
    p_reason: reason,
  });
  if (error) {
    console.error("commission adjustment failed", error.message);
    return json({ error: "Adjustment could not be completed. Confirm that the commission is approved and unpaid." }, 409);
  }
  return json({ revised_amount: data });
});
