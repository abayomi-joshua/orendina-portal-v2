import { requireAdmin, json, preflight, cleanText } from "../_shared/http.ts";

const allowed = new Set(["under_review","accepted","contacted","qualified","inspection_booked","negotiation","converted","closed","unqualified","disputed"]);

Deno.serve(async (req) => {
  const options = preflight(req); if (options) return options;
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  const admin = await requireAdmin(req);
  if (!admin) return json({ error: "Administrator access required" }, 403);
  let body: Record<string, unknown>;
  try { body = await req.json(); } catch { return json({ error: "Invalid JSON body" }, 400); }
  const leadId = cleanText(body.lead_id, 60);
  const status = cleanText(body.status, 30);
  const attributionDays = Number(body.attribution_days);
  if (!leadId || !allowed.has(status)) return json({ error: "Select a valid lead status" }, 400);
  const patch: Record<string, unknown> = {
    status, reviewed_by: admin.user.id, reviewed_at: new Date().toISOString(),
    updated_at: new Date().toISOString(),
  };
  if (status === "accepted") {
    if (!Number.isInteger(attributionDays) || attributionDays < 1 || attributionDays > 365) {
      return json({ error: "Set an attribution window from 1 to 365 days when accepting a lead" }, 400);
    }
    const start = new Date();
    patch.attribution_started_at = start.toISOString();
    patch.attribution_expires_at = new Date(start.getTime() + attributionDays * 86400000).toISOString();
  }
  const { data, error } = await admin.db.from("partner_leads").update(patch)
    .eq("id", leadId).select("id,partner_id,status,attribution_started_at,attribution_expires_at,reviewed_at").maybeSingle();
  if (error || !data) return json({ error: "Lead not found or could not be updated" }, 404);
  return json({ lead: data });
});
