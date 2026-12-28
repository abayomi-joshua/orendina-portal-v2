import { requireAdmin, json, preflight, cleanText } from "../_shared/http.ts";

Deno.serve(async (req) => {
  const options = preflight(req); if (options) return options;
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  const admin = await requireAdmin(req);
  if (!admin) return json({ error: "Administrator access required" }, 403);
  let body: Record<string, unknown>;
  try { body = await req.json(); } catch { return json({ error: "Invalid JSON body" }, 400); }
  const submissionId = cleanText(body.submission_id, 60);
  const decision = cleanText(body.decision, 20);
  const note = cleanText(body.review_note, 500);
  if (!submissionId || !["approved","rejected"].includes(decision)) return json({ error: "Choose a submission and an approval decision" }, 400);
  const { data, error } = await admin.db.rpc("review_partner_mission_submission", {
    p_submission_id: submissionId,
    p_admin_id: admin.user.id,
    p_decision: decision,
    p_review_note: note || null,
  });
  if (error) {
    console.error("mission review failed", error.message);
    return json({ error: "Mission submission could not be reviewed" }, 409);
  }
  return json({ status: data });
});
