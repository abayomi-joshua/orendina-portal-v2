import { requireAdmin, json, preflight, cleanText } from "../_shared/http.ts";

Deno.serve(async (req) => {
  const options = preflight(req); if (options) return options;
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  const admin = await requireAdmin(req);
  if (!admin) return json({ error: "Administrator access required" }, 403);
  let body: Record<string, unknown>;
  try { body = await req.json(); } catch { return json({ error: "Invalid JSON body" }, 400); }
  const paymentId = cleanText(body.payment_id, 60);
  const leadId = cleanText(body.lead_id, 60);
  const ruleId = cleanText(body.commission_rule_id, 60);
  if (!paymentId || !leadId || !ruleId) {
    return json({ error: "Payment, converted lead and commission rule are required" }, 400);
  }
  const { data, error } = await admin.db.rpc("attribute_confirmed_payment_commission", {
    p_payment_id: paymentId,
    p_lead_id: leadId,
    p_rule_id: ruleId,
    p_admin_id: admin.user.id,
  });
  if (error) {
    console.error("payment commission attribution failed", error.message);
    return json({ error: "Commission could not be attributed. Confirm the payment, customer, property, lead window and rule." }, 409);
  }
  return json({ commission_entry_id: data, status: "pending_review" }, 201);
});
