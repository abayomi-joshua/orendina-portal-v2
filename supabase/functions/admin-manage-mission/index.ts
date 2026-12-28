import { requireAdmin, json, preflight, cleanText } from "../_shared/http.ts";

Deno.serve(async (req) => {
  const options = preflight(req); if (options) return options;
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  const admin = await requireAdmin(req);
  if (!admin) return json({ error: "Administrator access required" }, 403);
  let body: Record<string, unknown>;
  try { body = await req.json(); } catch { return json({ error: "Invalid JSON body" }, 400); }
  const id = cleanText(body.id, 60);
  const title = cleanText(body.title, 160);
  const description = cleanText(body.description, 5000);
  const pointsReward = Number(body.points_reward ?? 0);
  const status = cleanText(body.status, 20);
  const startsAt = body.starts_at ? new Date(String(body.starts_at)) : null;
  const endsAt = body.ends_at ? new Date(String(body.ends_at)) : null;
  if (title.length < 3 || !Number.isInteger(pointsReward) || pointsReward < 0 || pointsReward > 10000 ||
      !["draft","active","completed","cancelled"].includes(status) ||
      (startsAt && !Number.isFinite(startsAt.getTime())) ||
      (endsAt && !Number.isFinite(endsAt.getTime())) ||
      (startsAt && endsAt && endsAt <= startsAt)) {
    return json({ error: "Check the mission title, points, status and dates" }, 400);
  }
  const patch = {
    title, description: description || null, points_reward: pointsReward, status,
    starts_at: startsAt?.toISOString() ?? null, ends_at: endsAt?.toISOString() ?? null,
    verification_required: true,
  };
  const query = id ? admin.db.from("partner_missions").update(patch).eq("id", id)
    : admin.db.from("partner_missions").insert({ ...patch, created_by: admin.user.id });
  const { data, error } = await query.select("id,title,points_reward,status,starts_at,ends_at").single();
  if (error) return json({ error: "Mission could not be saved" }, 409);
  return json({ mission: data }, id ? 200 : 201);
});
