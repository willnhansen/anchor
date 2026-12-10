#!/usr/bin/env bash
# Points the app at the local Supabase stack by writing Config/Secrets.xcconfig (untracked).
#   ./scripts/use-local-backend.sh         use the local stack (run `supabase start` first)
#   ./scripts/use-local-backend.sh --off   back to fully offline
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "${1:-}" == "--off" ]]; then
  rm -f Config/Secrets.xcconfig && echo "Backend off: the app runs offline." && exit 0
fi
eval "$(supabase status -o env | grep -E '^(API_URL|ANON_KEY)=')"
cat > Config/Secrets.xcconfig <<EOF
// Written by scripts/use-local-backend.sh. Untracked.
SUPABASE_URL = $(printf %s "$API_URL" | sed "s#://#:/\$()/#")
SUPABASE_ANON_KEY = $ANON_KEY
EOF
echo "App now points at $API_URL. Rebuild to pick it up."
