import { requireAdmin, json, preflight, cleanText } from "../_shared/http.ts";

Deno.serve(async (req) => {
  const options = preflight(req); if (options) return options;
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  const admin = await requireAdmin(req);
  if (!admin) return json({ error: "Administrator access required" }, 403);
  let body: Record<string, unknown>;
  try { body = await req.json(); } catch { return json({ error: "Invalid JSON body" }, 400); }
  const id = cleanText(body.id, 60);
  const eventId = cleanText(body.event_id, 60);
  const title = cleanText(body.title, 180);
  const externalUrl = cleanText(body.external_url, 1000);
  const duration = body.duration_seconds === null || body.duration_seconds === undefined || body.duration_seconds === ""
    ? null : Number(body.duration_seconds);
  if (!eventId || title.length < 3 || !/^https:\/\//i.test(externalUrl) ||
      (duration !== null && (!Number.isInteger(duration) || duration < 0))) {
    return json({ error: "Provide the event, recording title, HTTPS URL and valid duration" }, 400);
  }
  const { data: event } = await admin.db.from("events").select("id")
    .eq("id", eventId).maybeSingle();
  if (!event) return json({ error: "Event not found" }, 404);
  const publish = body.is_published === true;
  const patch = {
    event_id: eventId, title, external_url: externalUrl,
    storage_path: null, duration_seconds: duration,
    is_published: publish, published_at: publish ? new Date().toISOString() : null,
  };
  const query = id ? admin.db.from("event_recordings").update(patch).eq("id", id)
    : admin.db.from("event_recordings").insert(patch);
  const { data, error } = await query.select("id,event_id,title,external_url,duration_seconds,is_published").single();
  if (error) return json({ error: "Event recording could not be saved" }, 409);
  return json({ recording: data }, id ? 200 : 201);
});
