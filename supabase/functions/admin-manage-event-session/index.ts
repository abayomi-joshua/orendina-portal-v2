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
  const starts = body.starts_at ? new Date(String(body.starts_at)) : null;
  const ends = body.ends_at ? new Date(String(body.ends_at)) : null;
  if (!eventId || title.length < 3 ||
      (starts && !Number.isFinite(starts.getTime())) ||
      (ends && !Number.isFinite(ends.getTime())) ||
      (starts && ends && ends <= starts)) return json({ error: "Check the event session and dates" }, 400);
  const { data: event } = await admin.db.from("events").select("id")
    .eq("id", eventId).maybeSingle();
  if (!event) return json({ error: "Event not found" }, 404);
  const patch = {
    event_id: eventId, title, description: cleanText(body.description, 5000) || null,
    speaker_name: cleanText(body.speaker_name, 160) || null,
    starts_at: starts?.toISOString() ?? null, ends_at: ends?.toISOString() ?? null,
    stream_reference: cleanText(body.stream_reference, 1000) || null,
    sort_order: Number.isInteger(Number(body.sort_order)) ? Number(body.sort_order) : 0,
  };
  const query = id ? admin.db.from("event_sessions").update(patch).eq("id", id)
    : admin.db.from("event_sessions").insert(patch);
  const { data, error } = await query.select("id,event_id,title,speaker_name,starts_at,ends_at,sort_order").single();
  if (error) return json({ error: "Event session could not be saved" }, 409);
  return json({ session: data }, id ? 200 : 201);
});
