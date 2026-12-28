import { requireAdmin, json, preflight, cleanText } from "../_shared/http.ts";

Deno.serve(async (req) => {
  const options = preflight(req); if (options) return options;
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  const admin = await requireAdmin(req);
  if (!admin) return json({ error: "Administrator access required" }, 403);
  let body: Record<string, unknown>;
  try { body = await req.json(); } catch { return json({ error: "Invalid JSON body" }, 400); }
  const title = cleanText(body.title, 180);
  const resourceId = cleanText(body.resource_id, 60) || null;
  const passScore = Number(body.pass_score ?? 70);
  const points = Number(body.points_reward ?? 0);
  const attempts = Number(body.attempts_allowed ?? 3);
  const publishAfterCreate = body.status === "published";
  const questions = Array.isArray(body.questions) ? body.questions : [];
  if (title.length < 3 || !Number.isInteger(passScore) || passScore < 1 || passScore > 100 ||
      !Number.isInteger(points) || points < 0 || points > 10000 ||
      !Number.isInteger(attempts) || attempts < 1 || attempts > 20 ||
      questions.length < 1 || questions.length > 100) {
    return json({ error: "Check assessment title, score, points, attempt limit and questions" }, 400);
  }
  const prepared = questions.map((q, i) => {
    const item = q as Record<string, unknown>;
    const options = Array.isArray(item.options) ? item.options.filter(x => typeof x === "string").map(x => String(x).trim()).filter(Boolean) : [];
    const correct = cleanText(item.correct_answer, 500);
    return {
      question_text: cleanText(item.question_text, 1000),
      options, correct_answer: correct,
      explanation: cleanText(item.explanation, 1000) || null,
      sort_order: Number.isInteger(Number(item.sort_order)) ? Number(item.sort_order) : i,
    };
  });
  if (prepared.some(q => q.question_text.length < 5 || q.options.length < 2 || !q.correct_answer || !q.options.includes(q.correct_answer))) {
    return json({ error: "Every question needs text, at least two options and a correct answer included in those options" }, 400);
  }
  if (resourceId) {
    const { data: resource } = await admin.db.from("partner_learning_resources").select("id")
      .eq("id", resourceId).maybeSingle();
    if (!resource) return json({ error: "Learning resource not found" }, 404);
    if (body.status === "published") {
      const { data: publishedResource } = await admin.db.from("partner_learning_resources")
        .select("id").eq("id", resourceId).eq("status", "published").maybeSingle();
      if (!publishedResource) return json({ error: "Publish the linked learning resource before publishing its assessment" }, 409);
    }
  }
  const { data: assessment, error: assessmentError } = await admin.db.from("partner_learning_assessments").insert({
    resource_id: resourceId, title, instructions: cleanText(body.instructions, 5000) || null,
    pass_score: passScore, points_reward: points, attempts_allowed: attempts,
    status: "draft", created_by: admin.user.id,
  }).select("id,title,status").single();
  if (assessmentError || !assessment) return json({ error: "Assessment could not be created" }, 409);
  const { error: questionError } = await admin.db.from("partner_assessment_questions").insert(
    prepared.map(q => ({ ...q, assessment_id: assessment.id })),
  );
  if (questionError) {
    await admin.db.from("partner_learning_assessments").delete().eq("id", assessment.id);
    return json({ error: "Assessment questions could not be saved. The draft was rolled back." }, 409);
  }
  if (publishAfterCreate) {
    const { error: publishError } = await admin.db.from("partner_learning_assessments")
      .update({ status: "published", updated_at: new Date().toISOString() }).eq("id", assessment.id);
    if (publishError) return json({ error: "Questions were saved but the assessment could not be published" }, 202);
  }
  return json({ assessment: { ...assessment, status: publishAfterCreate ? "published" : "draft" },
    question_count: prepared.length, status: publishAfterCreate ? "published" : "draft" }, 201);
});
