import { adminClient, authenticatedUser, json, preflight, cleanText } from "../_shared/http.ts";

Deno.serve(async (req) => {
  const options = preflight(req); if (options) return options;
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  const auth = await authenticatedUser(req);
  if (!auth) return json({ error: "Authentication required" }, 401);
  let body: Record<string, unknown>;
  try { body = await req.json(); } catch { return json({ error: "Invalid JSON body" }, 400); }
  const assessmentId = cleanText(body.assessment_id, 60);
  const answers = body.answers;
  if (!assessmentId || !answers || typeof answers !== "object" || Array.isArray(answers)) {
    return json({ error: "Provide an assessment and your answers" }, 400);
  }
  const db = adminClient();
  const { data: partner } = await db.from("partner_profiles").select("id,status")
    .eq("id", auth.user.id).maybeSingle();
  if (!partner || partner.status !== "active") return json({ error: "An active partner account is required" }, 403);
  const { data, error } = await db.rpc("submit_partner_learning_assessment", {
    p_partner_id: auth.user.id,
    p_assessment_id: assessmentId,
    p_answers: answers,
  });
  if (error) {
    console.error("assessment submission failed", error.message);
    return json({ error: "Assessment could not be submitted. Check your answers and remaining attempts." }, 409);
  }
  return json(data);
});
