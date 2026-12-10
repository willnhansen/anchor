// Integration tests for invite-coach and accept-invite against the local stack.
// Run with ./scripts/test-functions.sh (needs `supabase start`).
import { assert, assertEquals, assertMatch } from "jsr:@std/assert@1";
import { createClient, type SupabaseClient } from "jsr:@supabase/supabase-js@2";

const URL_ = Deno.env.get("SUPABASE_URL")!;
const ANON = Deno.env.get("SUPABASE_ANON_KEY")!;
const SERVICE = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const admin = createClient(URL_, SERVICE, { auth: { persistSession: false } });
const run = crypto.randomUUID().slice(0, 8);

type Person = { id: string; token: string; db: SupabaseClient };

async function person(name: string): Promise<Person> {
  const email = `${name}-${run}@example.test`;
  const password = crypto.randomUUID();
  const { data, error } = await admin.auth.admin.createUser({
    email,
    password,
    email_confirm: true,
    user_metadata: { full_name: name },
  });
  if (error) throw error;
  const db = createClient(URL_, ANON, { auth: { persistSession: false } });
  const { data: session, error: signInError } = await db.auth.signInWithPassword({ email, password });
  if (signInError) throw signInError;
  return { id: data.user.id, token: session.session!.access_token, db };
}

async function call(fn: string, who: Person | null, body: unknown, init: RequestInit = {}) {
  const headers: Record<string, string> = { apikey: ANON, "Content-Type": "application/json" };
  if (who) headers.Authorization = `Bearer ${who.token}`;
  const res = await fetch(`${URL_}/functions/v1/${fn}`, {
    method: "POST",
    headers,
    body: typeof body === "string" ? body : JSON.stringify(body),
    ...init,
  });
  const text = await res.text();
  let parsed: Record<string, unknown> = {};
  try {
    parsed = JSON.parse(text);
  } catch { /* non-JSON gateway error */ }
  return { status: res.status, body: parsed };
}

const invite = (who: Person, extra: Record<string, unknown> = {}) =>
  call("invite-coach", who, { coach_name: "Coach", coach_email: "Coach@Example.com", ...extra });

const alice = await person("Alice");
const carol = await person("Carol");
const dave = await person("Dave");

Deno.test("invite-coach: needs a signed-in user", async () => {
  const r = await call("invite-coach", null, { coach_name: "C", coach_email: "c@example.com" });
  assertEquals(r.status, 401);
});

Deno.test("invite-coach: rejects bad input instead of ignoring it", async (t) => {
  const cases: [string, unknown, RegExp][] = [
    ["not JSON", "{oops", /JSON/],
    ["an array", "[]", /object/],
    ["a typo'd field", { coach_name: "C", coach_emial: "c@example.com" }, /unknown field.*coach_emial/],
    ["a missing name", { coach_email: "c@example.com" }, /coach_name/],
    ["a blank name", { coach_name: "   ", coach_email: "c@example.com" }, /coach_name/],
    ["a bad email", { coach_name: "C", coach_email: "not-an-email" }, /email/],
    ["threshold 0", { coach_name: "C", coach_email: "c@example.com", lapse_threshold_days: 0 }, /1 to 30/],
    ["threshold 2.5", { coach_name: "C", coach_email: "c@example.com", lapse_threshold_days: 2.5 }, /1 to 30/],
    ["threshold as a string", { coach_name: "C", coach_email: "c@example.com", lapse_threshold_days: "3" }, /1 to 30/],
    ["a non-boolean flag", { coach_name: "C", coach_email: "c@example.com", can_view_progress: "yes" }, /true or false/],
  ];
  for (const [label, body, message] of cases) {
    await t.step(label, async () => {
      const r = await call("invite-coach", alice, body);
      assertEquals(r.status, 400, JSON.stringify(r.body));
      assertMatch(String(r.body.error), message);
    });
  }
  const get = await fetch(`${URL_}/functions/v1/invite-coach`, {
    headers: { apikey: ANON, Authorization: `Bearer ${alice.token}` },
  });
  await get.body?.cancel();
  assertEquals(get.status, 405);
});

Deno.test("invite-coach: creates a pending link only its owner can see", async () => {
  const r = await invite(alice, { lapse_threshold_days: 4, can_view_progress: false });
  assertEquals(r.status, 201, JSON.stringify(r.body));
  assertMatch(String(r.body.invite_code), /^[A-HJ-NP-Z2-9]{4}-[A-HJ-NP-Z2-9]{4}$/);
  assertEquals(r.body.status, "pending");
  assertEquals(r.body.coach_email, "coach@example.com");
  assertEquals(r.body.lapse_threshold_days, 4);
  assertEquals(r.body.can_view_progress, false);
  const days = (Date.parse(String(r.body.expires_at)) - Date.now()) / 86_400_000;
  assert(days > 6.9 && days <= 7, `expires in ${days} days`);

  const mine = await alice.db.from("coach_links").select("id").eq("id", r.body.id);
  assertEquals(mine.data?.length, 1);
  const theirs = await carol.db.from("coach_links").select("id").eq("id", r.body.id);
  assertEquals(theirs.data?.length, 0, "a not-yet-linked coach can't read the invite row");
});

Deno.test("accept-invite: links the coach, who can then read progress", async () => {
  const { data: habit } = await alice.db.from("habits").insert({ name: "Run" }).select("id").single();
  const inv = await invite(alice);
  const code = String(inv.body.invite_code);

  const sloppy = ` ${code.replace("-", " ").toLowerCase()} `;
  const r = await call("accept-invite", carol, { code: sloppy });
  assertEquals(r.status, 200, JSON.stringify(r.body));
  assertEquals(r.body.status, "active");
  assertEquals(r.body.client_id, alice.id);
  assertEquals(r.body.client_name, "Alice");

  const seen = await carol.db.from("habits").select("id").eq("user_id", alice.id);
  assertEquals(seen.data?.map((h) => h.id), [habit!.id]);
  const link = await alice.db.from("coach_links").select("status, coach_id").eq("id", inv.body.id).single();
  assertEquals(link.data, { status: "active", coach_id: carol.id });

  const again = await call("accept-invite", dave, { code });
  assertEquals(again.status, 404, "a used code is dead");

  const second = await invite(alice);
  const dup = await call("accept-invite", carol, { code: second.body.invite_code });
  assertEquals(dup.status, 409, "already this client's coach");
});

Deno.test("accept-invite: rejects bad, own, cancelled and expired codes", async () => {
  assertEquals((await call("accept-invite", null, { code: "AAAA-BBBB" })).status, 401);
  assertEquals((await call("accept-invite", carol, {})).status, 400);
  assertEquals((await call("accept-invite", carol, { code: 12345678 })).status, 400);
  assertEquals((await call("accept-invite", carol, { code: "OOOO-1111" })).status, 400, "ambiguous characters");
  assertEquals((await call("accept-invite", carol, { code: "AAAA-BBBB", extra: 1 })).status, 400);
  assertEquals((await call("accept-invite", carol, { code: "ZZZZ-ZZZZ" })).status, 404);

  const own = await invite(alice);
  assertEquals((await call("accept-invite", alice, { code: own.body.invite_code })).status, 400);

  const cancelled = await invite(alice);
  const revoke = await alice.db.from("coach_links").update({ status: "revoked" }).eq("id", cancelled.body.id);
  assertEquals(revoke.error, null);
  assertEquals((await call("accept-invite", dave, { code: cancelled.body.invite_code })).status, 404);

  const old = await invite(alice);
  await admin.from("coach_links")
    .update({ created_at: new Date(Date.now() - 8 * 86_400_000).toISOString() })
    .eq("id", old.body.id);
  assertEquals((await call("accept-invite", dave, { code: old.body.invite_code })).status, 404);
});

Deno.test("accept-invite: two coaches racing on one code, exactly one wins", async () => {
  const client = await person("Racer");
  const a = await person("CoachA");
  const b = await person("CoachB");
  const inv = await invite(client);
  const results = await Promise.all([
    call("accept-invite", a, { code: inv.body.invite_code }),
    call("accept-invite", b, { code: inv.body.invite_code }),
  ]);
  assertEquals(results.map((r) => r.status).sort(), [200, 404]);
});

Deno.test("invite-coach: caps open invites", async () => {
  const client = await person("Busy");
  for (let i = 0; i < 5; i++) assertEquals((await invite(client)).status, 201);
  const r = await invite(client);
  assertEquals(r.status, 429);
  assertMatch(String(r.body.error), /cancel one/);
});
