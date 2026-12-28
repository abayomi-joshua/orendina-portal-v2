import { adminClient, authenticatedUser, json, preflight, cleanText, validEmail, normalizePhone } from "../_shared/http.ts";

Deno.serve(async (req) => {
  const options = preflight(req); if (options) return options;
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  const auth = await authenticatedUser(req);
  if (!auth) return json({ error: "Sign in to register for a property sales event" }, 401);
  let body: Record<string, unknown>;
  try { body = await req.json(); } catch { return json({ error: "Invalid JSON body" }, 400); }

  const eventId = cleanText(body.event_id, 60);
  const buyerName = cleanText(body.buyer_name, 120);
  const requestedEmail = cleanText(body.buyer_email, 254).toLowerCase();
  const buyerEmail = (auth.user.email ?? "").toLowerCase();
  if (!validEmail(buyerEmail) || (requestedEmail && requestedEmail !== buyerEmail)) {
    return json({ error: "Use the email address on your signed-in Orendina account" }, 400);
  }
  const buyerPhone = cleanText(body.buyer_phone, 40);
  const normalizedPhone = normalizePhone(buyerPhone);
  if (!eventId || buyerName.length < 2 || normalizedPhone.length < 10 || normalizedPhone.length > 15) {
    return json({ error: "Enter the event, buyer name and a valid phone number" }, 400);
  }
  if (body.terms_accepted !== true) return json({ error: "Accept the event terms to continue" }, 400);

  const db = adminClient();
  const { data: event, error: eventError } = await db.from("events")
    .select("id,event_type,status,visibility,registration_open_at,registration_close_at")
    .eq("id", eventId).maybeSingle();
  if (eventError || !event || event.event_type !== "property_sales" ||
      !["published", "registration_open", "live"].includes(event.status) ||
      event.visibility !== "public") {
    return json({ error: "This property sales event is not open for registration" }, 404);
  }
  const now = Date.now();
  if (event.registration_open_at && new Date(event.registration_open_at).getTime() > now) {
    return json({ error: "Registration has not opened yet" }, 409);
  }
  if (event.registration_close_at && new Date(event.registration_close_at).getTime() < now) {
    return json({ error: "Registration has closed" }, 409);
  }

  const userId = auth.user.id;
  const partnerCode = cleanText(body.partner_code, 32).toUpperCase();
  let partnerId: string | null = null;
  if (partnerCode) {
    const { data: partner } = await db.from("partner_profiles")
      .select("id,status").eq("partner_code", partnerCode).maybeSingle();
    if (!partner || partner.status !== "active" || partner.id === userId) {
      return json({ error: "The referral code is not valid for this registration" }, 400);
    }
    partnerId = partner.id;
  }
  const { data: existing } = await db.from("event_registrations")
    .select("id,status").eq("event_id", eventId).eq("user_id", userId).maybeSingle();
  if (existing) return json({ registration: existing, message: "You are already registered for this event" }, 200);

  const { data, error } = await db.from("event_registrations").insert({
    event_id: eventId,
    user_id: userId,
    partner_id: partnerId,
    buyer_name: buyerName,
    buyer_email: buyerEmail || null,
    buyer_phone: buyerPhone,
    terms_accepted_at: new Date().toISOString(),
  }).select("id,event_id,status,registered_at").single();
  if (error) {
    console.error("event registration failed", error.message);
    return json({ error: "We could not register you for this event" }, 400);
  }
  return json({ registration: data }, 201);
});
