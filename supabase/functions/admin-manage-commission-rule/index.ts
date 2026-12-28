import { requireAdmin, json, preflight, cleanText } from "../_shared/http.ts";

Deno.serve(async (req) => {
  const options = preflight(req); if (options) return options;
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  const admin = await requireAdmin(req);
  if (!admin) return json({ error: "Administrator access required" }, 403);
  let body: Record<string, unknown>;
  try { body = await req.json(); } catch { return json({ error: "Invalid JSON body" }, 400); }
  const name = cleanText(body.name, 120);
  const calculationType = cleanText(body.calculation_type, 20);
  const value = Number(body.calculation_value);
  const opportunityId = cleanText(body.opportunity_id, 60) || null;
  const version = Number(body.version ?? 1);
  const effectiveFrom = typeof body.effective_from === "string" ? new Date(body.effective_from) : new Date();
  const effectiveUntil = body.effective_until ? new Date(String(body.effective_until)) : null;
  if (name.length < 3 || !["percentage","fixed"].includes(calculationType) ||
      !Number.isFinite(value) || value <= 0 || !Number.isInteger(version) || version < 1 ||
      !Number.isFinite(effectiveFrom.getTime()) ||
      (effectiveUntil && (!Number.isFinite(effectiveUntil.getTime()) || effectiveUntil <= effectiveFrom))) {
    return json({ error: "Check the rule name, calculation type, value, version and effective dates" }, 400);
  }
  if (opportunityId) {
    const { data: opportunity } = await admin.db.from("opportunities").select("id")
      .eq("id", opportunityId).maybeSingle();
    if (!opportunity) return json({ error: "Opportunity not found" }, 404);
  }
  const { data, error } = await admin.db.from("commission_rules").insert({
    name, version, opportunity_id: opportunityId, calculation_type: calculationType,
    calculation_value: value, currency: "NGN",
    effective_from: effectiveFrom.toISOString(),
    effective_until: effectiveUntil?.toISOString() ?? null,
    is_active: body.is_active !== false, created_by: admin.user.id,
  }).select("id,name,version,opportunity_id,calculation_type,calculation_value,currency,effective_from,effective_until,is_active").single();
  if (error) {
    console.error("commission rule creation failed", error.message);
    return json({ error: "Rule could not be created. Use a new version number for an existing rule name." }, 409);
  }
  return json({ rule: data }, 201);
});
