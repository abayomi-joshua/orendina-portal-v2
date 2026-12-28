import { adminClient, authenticatedUser, json, preflight, cleanText } from "../_shared/http.ts";

Deno.serve(async (req) => {
  const options = preflight(req); if (options) return options;
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  const auth = await authenticatedUser(req);
  if (!auth) return json({ error: "Sign in to submit a mission" }, 401);
  let body: Record<string, unknown>;
  try { body = await req.json(); } catch { return json({ error: "Invalid JSON body" }, 400); }
  const missionId = cleanText(body.mission_id, 60);
  const submissionText = cleanText(body.submission_text, 10000);
  if (!missionId || submissionText.length < 10) return json({ error: "Provide the mission and a meaningful submission" }, 400);
  const db = adminClient();
  const { data: partner } = await db.from("partner_profiles")
    .select("id,status").eq("id", auth.user.id).maybeSingle();
  if (!partner || partner.status !== "active") return json({ error: "An active partner account is required" }, 403);
  const { data: mission } = await db.from("partner_missions")
    .select("id,title,status,starts_at,ends_at").eq("id", missionId).maybeSingle();
  if (!mission || mission.status !== "active") return json({ error: "This mission is not accepting submissions" }, 404);
  const now = Date.now();
  if (mission.starts_at && new Date(mission.starts_at).getTime() > now) return json({ error: "This mission has not started" }, 409);
  if (mission.ends_at && new Date(mission.ends_at).getTime() < now) return json({ error: "The mission deadline has passed" }, 409);
  const { data, error } = await db.from("partner_mission_submissions").insert({
    mission_id: missionId, partner_id: auth.user.id, submission_text: submissionText,
  }).select("id,mission_id,status,created_at").single();
  if (error) {
    console.error("mission submission failed", error.message);
    return json({ error: "You may already have submitted this mission, or the submission could not be saved" }, 409);
  }
  return json({ submission: data }, 201);
});
