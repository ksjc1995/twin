#!/bin/bash
# Puts build/website live on Cloudflare Pages, then tests the live site. The steps before it are in website/README.md.
set -euo pipefail
cd "$(dirname "$0")"
WRANGLER=./node_modules/.bin/wrangler  # only this one: another project's wrangler took that project's settings
NAME="$(sed -n 's/^name = "\(.*\)"$/\1/p' wrangler.toml)"
export WRANGLER_SEND_METRICS=false

node test.mjs
"$WRANGLER" pages project list --json | grep -q "\"$NAME\"" || "$WRANGLER" pages project create "$NAME" --production-branch main
"$WRANGLER" pages deploy --project-name "$NAME" --branch main --commit-dirty=true
# A new address needs a moment, and an old page can stay for some seconds: wait until the live site is this build, five times in a row.
SAME=0
for _ in $(seq 1 60); do
  curl -sf "https://$NAME.pages.dev/build.txt" | cmp -s - ../build/website/build.txt && SAME=$((SAME + 1)) || SAME=0
  [ "$SAME" -ge 5 ] && break
  sleep 1
done
node test.mjs "https://$NAME.pages.dev"
