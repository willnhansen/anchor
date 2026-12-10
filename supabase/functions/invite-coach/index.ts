// POST /functions/v1/invite-coach
// { coach_name, coach_email, can_view_progress?, receives_lapse_alerts?, lapse_threshold_days? }
// → 201 { id, invite_code, status, ..., expires_at }
//
// Creates a pending coach_links row for the caller. The coach redeems the code
// with accept-invite.
import {
  adminClient,
  handler,
  HttpError,
  INVITE_TTL_DAYS,
  json,
  makeInviteCode,
  readBody,
  requireUser,
} from "../_shared/http.ts";

const MAX_OPEN_INVITES = 5;
const EMAIL = /^[^@\s]+@[^@\s]+\.[^@\s]+$/;

const FIELDS = [
  "coach_name",
  "coach_email",
  "can_view_progress",
  "receives_lapse_alerts",
  "lapse_threshold_days",
] as const;

function text(body: Record<string, unknown>, key: string, max: number): string {
  const v = body[key];
  if (typeof v !== "string" || v.trim().length === 0) throw new HttpError(400, `${key} is required`);
  if (v.trim().length > max) throw new HttpError(400, `${key} is longer than ${max} characters`);
  return v.trim();
}

function flag(body: Record<string, unknown>, key: string, fallback: boolean): boolean {
  const v = body[key];
  if (v === undefined) return fallback;
  if (typeof v !== "boolean") throw new HttpError(400, `${key} must be true or false`);
  return v;
}

Deno.serve(handler(async (req) => {
  const admin = adminClient();
  const user = await requireUser(req, admin);
  const body = await readBody(req, FIELDS);

  const coachName = text(body, "coach_name", 60);
  const coachEmail = text(body, "coach_email", 254).toLowerCase();
  if (!EMAIL.test(coachEmail)) throw new HttpError(400, "coach_email doesn't look like an email address");
  const canView = flag(body, "can_view_progress", true);
  const alerts = flag(body, "receives_lapse_alerts", true);

  const threshold = body.lapse_threshold_days ?? 3;
  if (!Number.isInteger(threshold) || (threshold as number) < 1 || (threshold as number) > 30) {
    throw new HttpError(400, "lapse_threshold_days must be a whole number from 1 to 30");
  }

  const since = new Date(Date.now() - INVITE_TTL_DAYS * 86_400_000).toISOString();
  const { count, error: countError } = await admin
    .from("coach_links")
    .select("id", { count: "exact", head: true })
    .eq("client_id", user.id)
    .eq("status", "pending")
    .gte("created_at", since);
  if (countError) throw countError;
  if ((count ?? 0) >= MAX_OPEN_INVITES) {
    throw new HttpError(429, `you already have ${MAX_OPEN_INVITES} open invites; cancel one first`);
  }

  // Codes are random; retry the rare collision with an existing code.
  for (let attempt = 0; attempt < 5; attempt++) {
    const { data, error } = await admin
      .from("coach_links")
      .insert({
        client_id: user.id,
        coach_name: coachName,
        coach_email: coachEmail,
        invite_code: makeInviteCode(),
        can_view_progress: canView,
        receives_lapse_alerts: alerts,
        lapse_threshold_days: threshold,
      })
      .select("id, invite_code, status, coach_name, coach_email, can_view_progress, receives_lapse_alerts, lapse_threshold_days, created_at")
      .single();
    if (error?.code === "23505") continue;
    if (error) throw error;
    const expiresAt = new Date(new Date(data.created_at).getTime() + INVITE_TTL_DAYS * 86_400_000);
    return json(201, { ...data, expires_at: expiresAt.toISOString() });
  }
  throw new Error("could not generate a unique invite code");
}));
