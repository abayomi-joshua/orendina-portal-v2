import { requireAdmin, json, preflight, cleanText } from "../_shared/http.ts";

Deno.serve(async (req) => {
  const options = preflight(req); if (options) return options;
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  const admin = await requireAdmin(req);
  if (!admin) return json({ error: "Administrator access required" }, 403);
  let body: Record<string, unknown>;
  try { body = await req.json(); } catch { return json({ error: "Invalid JSON body" }, 400); }
  const partnerId = cleanText(body.partner_id, 60);
  const resourceId = cleanText(body.resource_id, 60);
  if (!partnerId || !resourceId) return json({ error: "Partner and resource are required" }, 400);
  const { data, error } = await admin.db.rpc("award_verified_learning_completion", {
    p_partner_id: partnerId,
    p_resource_id: resourceId,
    p_admin_id: admin.user.id,
  });
  if (error) {
    console.error("learning completion award failed", error.message);
    return json({ error: "Points could not be awarded. Verify the partner's completed progress first." }, 409);
  }
  return json({ points_awarded: data });
});
