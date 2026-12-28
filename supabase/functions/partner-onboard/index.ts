import { adminClient, authenticatedUser, json, preflight, cleanText } from "../_shared/http.ts";

Deno.serve(async (req) => {
  const options = preflight(req); if (options) return options;
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  const auth = await authenticatedUser(req);
  if (!auth) return json({ error: "Sign in to apply as a partner" }, 401);
  let body: Record<string, unknown>;
  try { body = await req.json(); } catch { return json({ error: "Invalid JSON body" }, 400); }
  const requiredAgreementVersion = Deno.env.get("PARTNER_AGREEMENT_VERSION") ?? "";
  const agreementVersion = cleanText(body.agreement_version, 40);
  if (!requiredAgreementVersion) return json({ error: "Partner agreement version is not configured yet" }, 503);
  if (body.accepted_agreement !== true || agreementVersion !== requiredAgreementVersion) {
    return json({ error: "Please accept the current partner agreement" }, 400);
  }
  const db = adminClient();
  const { data, error } = await db.rpc("request_partner_onboarding", {
    p_user_id: auth.user.id,
    p_agreement_version: agreementVersion,
    p_agreement_accepted: true,
  });
  if (error) {
    console.error("partner onboarding RPC failed", error.message);
    return json({ error: "We could not submit your partner application" }, 400);
  }
  return json({ partner: data, message: "Application received. Your account is pending review." }, 201);
});
