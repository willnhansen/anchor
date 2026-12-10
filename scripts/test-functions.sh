#!/usr/bin/env bash
# Integration tests for the Edge Functions. Needs the local stack: `supabase start`.
set -euo pipefail
cd "$(dirname "$0")/.."
eval "$(supabase status -o env | grep -E '^(API_URL|ANON_KEY|SERVICE_ROLE_KEY)=')"
export SUPABASE_URL="$API_URL" SUPABASE_ANON_KEY="$ANON_KEY" SUPABASE_SERVICE_ROLE_KEY="$SERVICE_ROLE_KEY"
exec deno test --allow-net --allow-env supabase/functions/tests/ "$@"
