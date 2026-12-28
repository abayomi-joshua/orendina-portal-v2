import { requireAdmin, json, preflight, cleanText } from "../_shared/http.ts";

Deno.serve(async (req) => {
  const options = preflight(req); if (options) return options;
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  const admin = await requireAdmin(req);
  if (!admin) return json({ error: "Administrator access required" }, 403);
  let body: Record<string, unknown>;
  try { body = await req.json(); } catch { return json({ error: "Invalid JSON body" }, 400); }
  const id = cleanText(body.id, 60);
  const title = cleanText(body.title, 180);
  const type = cleanText(body.resource_type, 30);
  const visibility = cleanText(body.visibility, 20);
  const status = cleanText(body.status, 20);
  const url = cleanText(body.external_url, 1000);
  const cover = cleanText(body.cover_url, 1000);
  const points = Number(body.points_reward ?? 0);
  const duration = body.duration_minutes === null || body.duration_minutes === undefined || body.duration_minutes === ""
    ? null : Number(body.duration_minutes);
  if (status === "published" && !url) return json({ error: "A published resource needs a secure HTTPS destination" }, 400);
  if (title.length < 3 || !["book","course","video","documentary","audio","template"].includes(type) ||
      !["public","partners"].includes(visibility) || !["draft","published","archived"].includes(status) ||
      !Number.isInteger(points) || points < 0 || points > 10000 ||
      (duration !== null && (!Number.isInteger(duration) || duration < 0)) ||
      (url && !/^https:\/\//i.test(url)) || (cover && !/^https:\/\//i.test(cover))) {
    return json({ error: "Check the resource title, type, visibility, status, URLs and rewards" }, 400);
  }
  const patch = {
    title, description: cleanText(body.description, 10000) || null,
    resource_type: type, visibility, status,
    external_url: url || null, cover_url: cover || null,
    author: cleanText(body.author, 160) || null,
    duration_minutes: duration, points_reward: points,
    sort_order: Number.isInteger(Number(body.sort_order)) ? Number(body.sort_order) : 0,
    updated_at: new Date().toISOString(),
  };
  const query = id ? admin.db.from("partner_learning_resources").update(patch).eq("id", id)
    : admin.db.from("partner_learning_resources").insert({ ...patch, created_by: admin.user.id });
  const { data, error } = await query.select("id,title,resource_type,visibility,status,external_url,points_reward").single();
  if (error) return json({ error: "Learning resource could not be saved" }, 409);
  return json({ resource: data }, id ? 200 : 201);
});
