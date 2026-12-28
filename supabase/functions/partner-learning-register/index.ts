import { adminClient, authenticatedUser, json, preflight } from "../_shared/http.ts";

Deno.serve(async (req) => {
  const options = preflight(req); if (options) return options;
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  const auth = await authenticatedUser(req);
  if (!auth) return json({ error: "Sign in to register for partner learning events" }, 401);
  let body: Record<string, unknown>;
  try { body = await req.json(); } catch { return json({ error: "Invalid JSON body" }, 400); }
  const eventId = typeof body.event_id === "string" ? body.event_id.trim() : "";
  if (!eventId) return json({ error: "Event is required" }, 400);

  const db = adminClient();
  const { data: partner } = await db.from("partner_profiles")
    .select("id,status").eq("id", auth.user.id).maybeSingle();
  if (!partner || partner.status !== "active") return json({ error: "An active partner account is required" }, 403);

  const { data: event } = await db.from("events")
    .select("id,event_type,status,visibility,registration_open_at,registration_close_at")
    .eq("id", eventId).maybeSingle();
  if (!event || !["partner_webinar","workshop","expert_spotlight"].includes(event.event_type) ||
      !["published","registration_open","live"].includes(event.status) ||
      !["partners","public"].includes(event.visibility)) {
    return json({ error: "This partner learning event is not open for registration" }, 404);
  }
  const now = Date.now();
  if (event.registration_open_at && new Date(event.registration_open_at).getTime() > now) return json({ error: "Registration has not opened" }, 409);
  if (event.registration_close_at && new Date(event.registration_close_at).getTime() < now) return json({ error: "Registration has closed" }, 409);

  const { data: existing } = await db.from("event_registrations")
    .select("id,status").eq("event_id", eventId).eq("user_id", auth.user.id).maybeSingle();
  if (existing) return json({ registration: existing, message: "You are already registered" });
  const { data, error } = await db.from("event_registrations").insert({
    event_id: eventId, user_id: auth.user.id, partner_id: auth.user.id,
    status: "registered",
  }).select("id,event_id,status,registered_at").single();
  if (error) {
    console.error("partner learning registration failed", error.message);
    return json({ error: "Registration could not be completed" }, 400);
  }
  return json({ registration: data }, 201);
});
