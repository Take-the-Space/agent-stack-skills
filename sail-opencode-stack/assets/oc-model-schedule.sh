#!/bin/bash
# Model schedule guard: switches the global "model" in opencode.json by time of day.
# Use it when part of the day is cheaper on a subscription provider and the rest on
# a pay-per-token one. Both models and the peak windows are configured below —
# values are examples, set your own.
# Idempotent: rewrites the file only when the model actually changes.
# Called from oc_super.sh with a ~60 s throttle (or by its own loop).

CFG=${CFG:-/root/.config/opencode/opencode.json}
LOG=${LOG:-/root/oc-logs/model-sched.log}
STAMP=${STAMP:-/run/oc-model-sched.last}

# --- policy (edit here) -------------------------------------------------
PEAK_MODEL=${PEAK_MODEL:-sail/glm-5.3-flash-balanced}
OFFPEAK_MODEL=${OFFPEAK_MODEL:-sail/glm-5.3-flash}
# Peak windows: Mon-Fri, "HH:MM-HH:MM" in UTC, comma separated.
PEAK_WINDOWS=${PEAK_WINDOWS:-"01:00-04:00,06:00-10:00"}
# ------------------------------------------------------------------------

mkdir -p "$(dirname "$LOG")"
now=$(date +%s)
if [ -f "$STAMP" ] && [ $((now - $(cat "$STAMP" 2>/dev/null || echo 0))) -lt 60 ]; then
  exit 0
fi
echo "$now" > "$STAMP"

CFG="$CFG" LOG="$LOG" PEAK_MODEL="$PEAK_MODEL" OFFPEAK_MODEL="$OFFPEAK_MODEL" \
PEAK_WINDOWS="$PEAK_WINDOWS" python3 - <<'EOF' >> "$LOG" 2>&1
import json, datetime, os, tempfile, sys

CFG = os.environ["CFG"]
PEAK_MODEL = os.environ["PEAK_MODEL"]
OFFPEAK_MODEL = os.environ["OFFPEAK_MODEL"]
WINDOWS = os.environ["PEAK_WINDOWS"]

def in_peak(now):
    if now.weekday() >= 5:
        return False
    h = now.hour + now.minute / 60
    for w in WINDOWS.split(","):
        a, b = w.strip().split("-")
        ah, am = (int(x) for x in a.split(":"))
        bh, bm = (int(x) for x in b.split(":"))
        if ah + am / 60 <= h < bh + bm / 60:
            return True
    return False

now = datetime.datetime.now(datetime.timezone.utc)
peak = in_peak(now)
want = PEAK_MODEL if peak else OFFPEAK_MODEL

with open(CFG) as f:
    cfg = json.load(f)
cur = cfg.get("model")
if cur == want:
    sys.exit(0)
cfg["model"] = want
fd, tmp = tempfile.mkstemp(dir=os.path.dirname(CFG))
with os.fdopen(fd, "w") as f:
    json.dump(cfg, f, indent=2, ensure_ascii=False)
    f.write("\n")
os.replace(tmp, CFG)
os.chmod(CFG, 0o600)
print(f"{now.isoformat()} model: {cur} -> {want} ({'PEAK' if peak else 'off-peak'})", flush=True)
EOF
