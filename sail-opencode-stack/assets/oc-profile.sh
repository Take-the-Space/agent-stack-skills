#!/bin/bash
# Configuration profile switcher.
# A profile is a directory under /root/.config/opencode/profiles/<name>/ holding
#   opencode.json, agents/*.md, oc-model-schedule.sh (optional)
# Usage:
#   oc-profile.sh status   — show the active profile
#   oc-profile.sh <name>   — install that profile (service restart required)
# Create your own profiles; none are shipped with the skill.
set -euo pipefail
BASE=${BASE:-/root/.config/opencode}
PROFILES="$BASE/profiles"
name="${1:-}"

case "$name" in
  ""|status)
    if [ -f "$PROFILES/active" ]; then echo "active: $(cat "$PROFILES/active")"; else echo "active: unknown"; fi
    exit 0;;
esac

p="$PROFILES/$name"
if [ ! -f "$p/opencode.json" ]; then
  echo "profile '$name' not found ($p)" >&2
  echo "available:" >&2
  ls -1 "$PROFILES" 2>/dev/null | grep -v '^active$' >&2 || true
  exit 1
fi

cp "$p/opencode.json" "$BASE/opencode.json" && chmod 600 "$BASE/opencode.json"
[ -d "$p/agents" ] && mkdir -p "$BASE/agents" && cp "$p"/agents/*.md "$BASE/agents/"
if [ -f "$p/oc-model-schedule.sh" ]; then
  cp "$p/oc-model-schedule.sh" /root/oc-model-schedule.sh && chmod +x /root/oc-model-schedule.sh
  rm -f /run/oc-model-sched.last
  bash /root/oc-model-schedule.sh || true
fi
echo "$name" > "$PROFILES/active"
echo "profile: $name — restart the service to apply"
