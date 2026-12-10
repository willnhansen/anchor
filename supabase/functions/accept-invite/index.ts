// POST /functions/v1/accept-invite   { code }   → 200 { id, client_id, client_name, status, ... }
//
// The signed-in coach redeems a pending invite. The code is a bearer secret
// (32^8 possibilities); an unknown, used, revoked or expired code all return
// the same 404 so codes can't be probed.
import {
  adminClient,
  handler,
  HttpError,
  INVITE_TTL_DAYS,
  json,
  normalizeInviteCode,
  readBody,
  requireUser,
} from "../_shared/http.ts";

const NOT_FOUND = "that invite code isn't valid (it may have expired or been cancelled)";

Deno.serve(handler(async (req) => {
  const admin = adminClient();
  const user = await requireUser(req, admin);
  const body = await readBody(req, ["code"]);

  if (typeof body.code !== "string") throw new HttpError(400, "code is required");
  const code = normalizeInviteCode(body.code);
  if (!code) throw new HttpError(400, "invite codes look like ABCD-EFGH");

  const { data: link, error } = await admin
    .from("coach_links")
    .select("id, client_id, status, created_at")
    .eq("invite_code", code)
    .maybeSingle();
  if (error) throw error;

  const expired = link && Date.now() - new Date(link.created_at).getTime() > INVITE_TTL_DAYS * 86_400_000;
  if (!link || link.status !== "pending" || expired) throw new HttpError(404, NOT_FOUND);
  if (link.client_id === user.id) throw new HttpError(400, "you can't be your own coach");

  const { data: existing, error: existingError } = await admin
    .from("coach_links")
    .select("id")
    .eq("client_id", link.client_id)
    .eq("coach_id", user.id)
    .eq("status", "active")
    .maybeSingle();
  if (existingError) throw existingError;
  if (existing) throw new HttpError(409, "you're already this person's coach");

  // Conditional on still being pending, so two coaches racing on one code can't both win.
  const { data: accepted, error: updateError } = await admin
    .from("coach_links")
    .update({ coach_id: user.id, status: "active", activated_at: new Date().toISOString() })
    .eq("id", link.id)
    .eq("status", "pending")
    .is("coach_id", null)
    .select("id, client_id, status, can_view_progress, receives_lapse_alerts, lapse_threshold_days, activated_at")
    .maybeSingle();
  if (updateError?.code === "23505") throw new HttpError(409, "you're already this person's coach");
  if (updateError) throw updateError;
  if (!accepted) throw new HttpError(404, NOT_FOUND);

  const { data: profile } = await admin
    .from("profiles")
    .select("display_name")
    .eq("id", accepted.client_id)
    .maybeSingle();

  return json(200, { ...accepted, client_name: profile?.display_name ?? null });
}));
