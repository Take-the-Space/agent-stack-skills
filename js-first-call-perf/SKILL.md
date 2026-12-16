---
name: js-first-call-perf
scope: coding
description: How to hit a strict first-call latency budget in JS/TS (e.g. "buildProfile < 50 ms on 131k rows"). Use when a spec gives a cold-start millisecond budget, a measured function is 1.5-3x over it, or someone blames "slow code" that turns out to be cold-JIT or ICU init. Covers measuring cold vs warm in a fresh node process, localeCompare's 12-30 ms ICU startup, numeric Map keys vs string keys, and splitting the hot loop from post-processing.
metadata:
  opencode/autoinvoke: false
---

# First-call latency in JS

A measurement and tuning discipline for "must run in N ms" budgets that are checked on the first call after module load.

## 1. Measure the right thing

- Cold = fresh `node` process, import module, one call. Warm = same function called a second time. They differ 2-5x in V8 (Ignition interpreter vs optimized code), so never tune or report the warm number when the spec says "first pass".
- Harness:

```bash
cat > /tmp/opencode/perf.mjs <<'EOF'
import { readFileSync } from "node:fs";
const rows = JSON.parse(readFileSync("data.json", "utf8"));   // parsed BEFORE the timer
const { buildProfile } = await import("/abs/path/src/file.ts");
const t = performance.now();
const p = buildProfile(rows, "some-key");
console.log(p.count, (performance.now() - t).toFixed(2) + "ms");
EOF
for i in $(seq 1 10); do node --experimental-strip-types /tmp/opencode/perf.mjs; done
```

- Report median and worst of ~10 fresh runs, not one number. Shared VMs give 20-40% noise; a single 55 ms run on a 30 ms median is the machine, not the code.
- Isolate stages: copy the file to `/tmp`, `sed` `function X` to `export function X`, time each stage separately in one process (first stage pays its own cold cost).

## 2. Suspicious default: `localeCompare`

First `localeCompare` call lazily initializes ICU collation: measured 12-27 ms on a cold process, even for a 400-element sort. For ASCII keys (zero-padded months `YYYY.MM`, ECO codes, latin names) code-unit compare is identical in result and ~40x cheaper:

```ts
const cmpStr = (x: string, y: string) => (x < y ? -1 : x > y ? 1 : 0);
```

Only keep `localeCompare` where human collation is a requirement (accented/cyrillic user-facing lists) and warm it before the timer.

## 3. Cheap wins inside the scan

- Numeric `Map` keys beat string keys: build `year * 100 + month` instead of slicing `"YYYY.MM"`; string keys allocate and hash a fresh string per row.
- Do not transform work that only needs aggregates later: e.g. group totals (A-E) can be summed in post-processing from an already-collected `Map<code, count>` instead of 5 comparisons per row.
- Parse only what is needed: keep `Number(s.slice(0, 4))` — hand-rolled `charCodeAt` digit parsing measured no faster and reads worse.
- Splitting the hot loop into `aggregate()` + `finishProfile()` helps mostly for code clarity; sorting/top-N in post-processing is where `localeCompare` and spreads hide.

## 4. Verify correctness after tuning

Rebuild an independent recount (regex + plain loops over the raw JSON, no shared code) and diff every output field — including tie-break order, month formatting, and empty/masked inputs. Cheap optimizations (numeric keys, derived totals) are exactly where off-by-one masks creep in.
