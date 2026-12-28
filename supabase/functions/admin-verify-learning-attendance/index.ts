import { requireAdmin, json, preflight, cleanText, adminClient } from "../_shared/http.ts";

Deno.serve(async (req) => {
  const options = preflight(req); if (options) return options;
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  const admin = await requireAdmin(req);
  if (!admin) return json({ error: "Administrator access required" }, 403);
  let body: Record<string, unknown>;
  try { body = await req.json(); } catch { return json({ error: "Invalid JSON body" }, 400); }
  const registrationId = cleanText(body.registration_id, 60);
  const points = Number(body.points ?? 0);
  const note = cleanText(body.note, 500);
  if (!registrationId || !Number.isInteger(points) || points < 0 || points > 1000) {
    return json({ error: "Provide a registration and a points value from 0 to 1000" }, 400);
  }
  const db = adminClient();
  const { data, error } = await db.rpc("verify_partner_learning_attendance", {
    p_registration_id: registrationId,
    p_admin_id: admin.user.id,
    p_points: points,
    p_note: note || null,
  });
  if (error) {
    console.error("attendance verification failed", error.message);
    return json({ error: "Attendance could not be verified" }, 400);
  }
  return json({ status: data, points_awarded: points });
});
