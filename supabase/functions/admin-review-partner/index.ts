import { requireAdmin, json, preflight, cleanText } from "../_shared/http.ts";

Deno.serve(async (req) => {
  const options = preflight(req); if (options) return options;
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  const admin = await requireAdmin(req);
  if (!admin) return json({ error: "Administrator access required" }, 403);
  let body: Record<string, unknown>;
  try { body = await req.json(); } catch { return json({ error: "Invalid JSON body" }, 400); }
  const partnerId = cleanText(body.partner_id, 60);
  const status = cleanText(body.status, 20);
  const reviewNote = cleanText(body.review_note, 500);
  if (!partnerId || !["active","suspended","rejected"].includes(status)) {
    return json({ error: "Choose a partner and a valid review decision" }, 400);
  }
  const { data, error } = await admin.db.from("partner_profiles").update({
    status, reviewed_by: admin.user.id, reviewed_at: new Date().toISOString(),
    review_note: reviewNote || null, updated_at: new Date().toISOString(),
  }).eq("id", partnerId).eq("status", "pending")
    .select("id,partner_code,status,reviewed_at").maybeSingle();
  if (error || !data) return json({ error: "Partner application not found or already reviewed" }, 409);
  return json({ partner: data });
});
