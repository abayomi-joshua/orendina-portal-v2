import { adminClient, authenticatedUser, json, preflight } from "../_shared/http.ts";

Deno.serve(async (req) => {
  const options = preflight(req); if (options) return options;
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  const auth = await authenticatedUser(req);
  if (!auth) return json({ error: "Authentication required" }, 401);
  let body: Record<string, unknown>;
  try { body = await req.json(); } catch { return json({ error: "Invalid JSON body" }, 400); }
  const resourceId = typeof body.resource_id === "string" ? body.resource_id.trim() : "";
  const progress = Number(body.progress_percent);
  const position = Number(body.last_position_seconds ?? 0);
  if (!resourceId || !Number.isFinite(progress) || progress < 0 || progress > 100 ||
      !Number.isInteger(position) || position < 0) {
    return json({ error: "Provide a resource, progress from 0 to 100 and a valid playback position" }, 400);
  }
  const db = adminClient();
  const { data: partner } = await db.from("partner_profiles").select("id,status")
    .eq("id", auth.user.id).maybeSingle();
  if (!partner || partner.status !== "active") return json({ error: "An active partner account is required" }, 403);
  const { data, error } = await db.rpc("update_partner_learning_progress", {
    p_partner_id: auth.user.id,
    p_resource_id: resourceId,
    p_progress_percent: progress,
    p_last_position_seconds: position,
  });
  if (error) {
    console.error("learning progress update failed", error.message);
    return json({ error: "Learning progress could not be saved" }, 409);
  }
  return json(data);
});
