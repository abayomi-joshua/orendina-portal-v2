import { requireAdmin, json, preflight, cleanText } from "../_shared/http.ts";

const types = new Set(["property_sales","partner_webinar","workshop","expert_spotlight","recording"]);
const statuses = new Set(["draft","scheduled","published","registration_open","live","completed","cancelled","archived"]);
const visibilities = new Set(["public","partners","private"]);
function optionalDate(value: unknown): string | null | false {
  if (value === null || value === undefined || value === "") return null;
  if (typeof value !== "string" || !Number.isFinite(Date.parse(value))) return false;
  return new Date(value).toISOString();
}

Deno.serve(async (req) => {
  const options = preflight(req); if (options) return options;
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  const admin = await requireAdmin(req);
  if (!admin) return json({ error: "Administrator access required" }, 403);
  let body: Record<string, unknown>;
  try { body = await req.json(); } catch { return json({ error: "Invalid JSON body" }, 400); }

  const id = cleanText(body.id, 60);
  const title = cleanText(body.title, 160);
  const slug = cleanText(body.slug, 180).toLowerCase().replace(/[^a-z0-9-]+/g, "-").replace(/^-|-$/g, "");
  const eventType = cleanText(body.event_type, 40);
  const visibility = cleanText(body.visibility, 20);
  const status = cleanText(body.status, 30);
  const startsAt = optionalDate(body.starts_at);
  const endsAt = optionalDate(body.ends_at);
  const opensAt = optionalDate(body.registration_open_at);
  const closesAt = optionalDate(body.registration_close_at);
  if (title.length < 3 || !slug || !types.has(eventType) || !visibilities.has(visibility) || !statuses.has(status)) {
    return json({ error: "Provide a title, slug, valid event type, visibility and status" }, 400);
  }
  if ([startsAt, endsAt, opensAt, closesAt].includes(false)) return json({ error: "One or more dates are invalid" }, 400);
  if (startsAt && endsAt && Date.parse(endsAt) <= Date.parse(startsAt)) return json({ error: "Event end must be after its start" }, 400);
  if (opensAt && closesAt && Date.parse(closesAt) <= Date.parse(opensAt)) return json({ error: "Registration close must be after it opens" }, 400);
  const capacity = body.capacity === null || body.capacity === undefined || body.capacity === "" ? null : Number(body.capacity);
  if (capacity !== null && (!Number.isInteger(capacity) || capacity < 0)) return json({ error: "Capacity must be a non-negative whole number" }, 400);
  const streamUrl = cleanText(body.livestream_url, 500);
  if (streamUrl && !/^https:\/\//i.test(streamUrl)) return json({ error: "Livestream URL must use HTTPS" }, 400);

  if (id) {
    const { data: existingEvent } = await admin.db.from("events")
      .select("id,event_type").eq("id", id).maybeSingle();
    if (!existingEvent) return json({ error: "Event not found" }, 404);
    if (existingEvent.event_type !== eventType) {
      const { count } = await admin.db.from("event_property_offers")
        .select("id", { count: "exact", head: true }).eq("event_id", id);
      if ((count ?? 0) > 0) return json({ error: "Event type cannot change after property offers have been attached" }, 409);
    }
  }

  const patch = {
    title, slug, description: cleanText(body.description, 10000) || null,
    event_type: eventType, visibility, status,
    starts_at: startsAt, ends_at: endsAt,
    registration_open_at: opensAt, registration_close_at: closesAt,
    timezone: cleanText(body.timezone, 80) || "Africa/Lagos",
    capacity, venue: cleanText(body.venue, 250) || null,
    livestream_url: streamUrl || null, host_name: cleanText(body.host_name, 160) || null,
    metadata: body.metadata && typeof body.metadata === "object" && !Array.isArray(body.metadata) ? body.metadata : {},
    updated_at: new Date().toISOString(),
    published_at: ["published","registration_open","live"].includes(status) ? new Date().toISOString() : null,
  };
  const query = id
    ? admin.db.from("events").update(patch).eq("id", id)
    : admin.db.from("events").insert({ ...patch, created_by: admin.user.id });
  const { data, error } = await query.select("id,title,slug,event_type,visibility,status,starts_at,ends_at").single();
  if (error) {
    console.error("event save failed", error.message);
    return json({ error: "Event could not be saved. Check whether the slug is already in use." }, 409);
  }
  return json({ event: data }, id ? 200 : 201);
});
