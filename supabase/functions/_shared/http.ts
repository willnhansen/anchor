// Shared helpers for Anchor's Edge Functions.
import { createClient, type SupabaseClient, type User } from "jsr:@supabase/supabase-js@2";

export class HttpError extends Error {
  constructor(public status: number, message: string) {
    super(message);
  }
}

export function json(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

/** Service-role client. Bypasses RLS, so every query must scope by the caller itself. */
export function adminClient(): SupabaseClient {
  const url = Deno.env.get("SUPABASE_URL");
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !key) throw new Error("SUPABASE_URL / SUPABASE_SERVICE_ROLE_KEY not set");
  return createClient(url, key, { auth: { persistSession: false, autoRefreshToken: false } });
}

/** The signed-in caller, from the bearer token. 401 if missing or invalid. */
export async function requireUser(req: Request, admin: SupabaseClient): Promise<User> {
  const token = req.headers.get("Authorization")?.match(/^Bearer\s+(.+)$/i)?.[1];
  if (!token) throw new HttpError(401, "sign in first");
  const { data, error } = await admin.auth.getUser(token);
  if (error || !data.user) throw new HttpError(401, "sign in first");
  if (data.user.is_anonymous) throw new HttpError(403, "anonymous accounts can't link coaches");
  return data.user;
}

/**
 * Parses a JSON object body and rejects anything not in `allowed`, so a typo'd
 * field is an error instead of being silently ignored.
 */
export async function readBody(req: Request, allowed: readonly string[]): Promise<Record<string, unknown>> {
  if (req.method !== "POST") throw new HttpError(405, "use POST");
  let body: unknown;
  try {
    body = await req.json();
  } catch {
    throw new HttpError(400, "body must be JSON");
  }
  if (typeof body !== "object" || body === null || Array.isArray(body)) {
    throw new HttpError(400, "body must be a JSON object");
  }
  const unknown = Object.keys(body).filter((k) => !allowed.includes(k));
  if (unknown.length > 0) throw new HttpError(400, `unknown field(s): ${unknown.join(", ")}`);
  return body as Record<string, unknown>;
}

export function handler(fn: (req: Request) => Promise<Response>) {
  return async (req: Request): Promise<Response> => {
    try {
      return await fn(req);
    } catch (e) {
      if (e instanceof HttpError) return json(e.status, { error: e.message });
      console.error(e);
      return json(500, { error: "something went wrong" });
    }
  };
}

// Invite codes: XXXX-XXXX from an alphabet without 0/O/1/I (matches the app and the DB check).
export const CODE_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
export const INVITE_TTL_DAYS = 7;

export function makeInviteCode(): string {
  // 32 symbols divides 256 evenly, so `byte % 32` is unbiased.
  const bytes = crypto.getRandomValues(new Uint8Array(8));
  const chars = Array.from(bytes, (b) => CODE_ALPHABET[b % 32]);
  return `${chars.slice(0, 4).join("")}-${chars.slice(4).join("")}`;
}

/** Accepts "abcd efgh", "ABCD-EFGH", "abcdefgh". Returns null if it can't be a valid code. */
export function normalizeInviteCode(raw: string): string | null {
  const compact = raw.toUpperCase().replace(/[\s-]/g, "");
  if (compact.length !== 8) return null;
  if ([...compact].some((c) => !CODE_ALPHABET.includes(c))) return null;
  return `${compact.slice(0, 4)}-${compact.slice(4)}`;
}
