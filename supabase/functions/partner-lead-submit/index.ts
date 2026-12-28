import { adminClient, authenticatedUser, json, preflight, cleanText, normalizePhone, validEmail } from "../_shared/http.ts";

Deno.serve(async (req) => {
  const options = preflight(req); if (options) return options;
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  const auth = await authenticatedUser(req);
  if (!auth) return json({ error: "Authentication required" }, 401);
  let body: Record<string, unknown>;
  try { body = await req.json(); } catch { return json({ error: "Invalid JSON body" }, 400); }

  const fullName = cleanText(body.full_name, 120);
  const phone = cleanText(body.phone, 40);
  const normalizedPhone = normalizePhone(phone);
  const email = cleanText(body.email, 254).toLowerCase();
  const location = cleanText(body.location, 120);
  const opportunityId = cleanText(body.opportunity_id, 60);
  if (!opportunityId) return json({ error: "Select the property opportunity this lead is interested in" }, 400);
  if (fullName.length < 2 || normalizedPhone.length < 10 || normalizedPhone.length > 15) {
    return json({ error: "Enter the lead's name and a valid phone number" }, 400);
  }
  if (email && !validEmail(email)) return json({ error: "Enter a valid email address" }, 400);
  if (body.consent_confirmed !== true) return json({ error: "Confirm that the lead agreed to be contacted" }, 400);

  const db = adminClient();
  const { data: partner, error: partnerError } = await db.from("partner_profiles")
    .select("id,status").eq("id", auth.user.id).maybeSingle();
  if (partnerError || !partner || partner.status !== "active") {
    return json({ error: "Only approved active partners can register leads" }, 403);
  }

  const { data: duplicate } = await db.from("partner_leads")
    .select("id,partner_id,status,created_at")
    .eq("normalized_phone", normalizedPhone)
    .not("status", "in", '("unqualified")')
    .limit(1).maybeSingle();
  if (duplicate) {
    return json({
      error: "This contact is already in the lead register. Submit an attribution review instead of creating another record.",
      duplicate: { lead_id: duplicate.id, status: duplicate.status, created_at: duplicate.created_at },
    }, 409);
  }

  if (opportunityId) {
    const { data: opportunity } = await db.from("opportunities")
      .select("id").eq("id", opportunityId).eq("status", "Active").maybeSingle();
    if (!opportunity) return json({ error: "That property opportunity is not currently available" }, 400);
  }

  const { data, error } = await db.from("partner_leads").insert({
    partner_id: auth.user.id,
    full_name: fullName,
    email: email || null,
    phone,
    normalized_phone: normalizedPhone,
    location: location || null,
    opportunity_id: opportunityId || null,
    source: "partner_referral",
    consent_at: new Date().toISOString(),
  }).select("id,full_name,status,created_at").single();
  if (error) {
    console.error("lead insert failed", error.message);
    return json({ error: "We could not register this lead" }, 400);
  }
  return json({ lead: data }, 201);
});
