import { adminClient, authenticatedUser, json, preflight, cleanText } from "../_shared/http.ts";

Deno.serve(async (req) => {
  const options = preflight(req); if (options) return options;
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  const auth = await authenticatedUser(req);
  if (!auth) return json({ error: "Authentication required" }, 401);
  let body: Record<string, unknown>;
  try { body = await req.json(); } catch { return json({ error: "Invalid JSON body" }, 400); }
  const assessmentId = cleanText(body.assessment_id, 60);
  if (!assessmentId) return json({ error: "Assessment is required" }, 400);
  const db = adminClient();
  const { data: partner } = await db.from("partner_profiles").select("id,status")
    .eq("id", auth.user.id).maybeSingle();
  if (!partner || partner.status !== "active") return json({ error: "An active partner account is required" }, 403);
  const { data: assessment } = await db.from("partner_learning_assessments")
    .select("id,title,instructions,pass_score,attempts_allowed,resource_id")
    .eq("id", assessmentId).eq("status", "published").maybeSingle();
  if (!assessment) return json({ error: "Assessment is not available" }, 404);
  if (assessment.resource_id) {
    const { data: resource } = await db.from("partner_learning_resources")
      .select("id").eq("id", assessment.resource_id).eq("status", "published").maybeSingle();
    if (!resource) return json({ error: "The learning material for this assessment is not available" }, 404);
  }
  const { data: questions, error } = await db.from("partner_assessment_questions")
    .select("id,question_text,options,sort_order")
    .eq("assessment_id", assessmentId).order("sort_order");
  if (error || !questions?.length) return json({ error: "Assessment questions are not available" }, 404);
  const { count } = await db.from("partner_assessment_attempts")
    .select("id", { count: "exact", head: true })
    .eq("assessment_id", assessmentId).eq("partner_id", auth.user.id);
  const used = count ?? 0;
  if (used >= assessment.attempts_allowed) return json({ error: "Assessment attempt limit reached" }, 409);
  return json({
    assessment: { id: assessment.id, title: assessment.title, instructions: assessment.instructions,
      pass_score: assessment.pass_score, attempts_allowed: assessment.attempts_allowed,
      attempts_used: used, attempts_remaining: Math.max(0, assessment.attempts_allowed - used) },
    questions,
  });
});
