#!/usr/bin/env bash
# What came in lately, newest first: SENTRY_ORG=… ci/reports.sh [mac|windows|android] [days]
# Needs Sentry's own program `sentry`, signed in. The organisation's name comes from outside: it does not belong into the repository.
set -euo pipefail
: "${SENTRY_ORG:?set SENTRY_ORG}"
which="${1:-}"; days="${2:-7}"
for p in $(sentry project list "$SENTRY_ORG/" --json | python3 -I -c 'import json,sys; d=json.load(sys.stdin); print(*[p["slug"] for p in (d["data"] if isinstance(d,dict) else d)])'); do
  case "$p" in *"$which"*) echo "== $p"; sentry issue list "$SENTRY_ORG/$p" --query "is:unresolved" --sort date --period "${days}d" ;; esac
done
