---
name: seo-copywriter
scope: content
description: End-to-end English SEO article pipeline (brief → draft → humanize → score → fact-check → ZeroGPT) that must read as one human author. Use when writing or rewriting SEO articles, when a text has to pass an AI detector, when "humanizing" copy toward a fixed voice, or when checking that facts/numbers survived a rewrite. Covers the scripts in <WORKSPACE_ROOT>/seo-copywriter-agent, the VOICE.md framework, the local RoBERTa scorer (pass ≥ 80, target ≥ 90), and the manual ZeroGPT step.
metadata:
  opencode/autoinvoke: false
---

# SEO copywriter pipeline

Project root: `<WORKSPACE_ROOT>/seo-copywriter-agent`. Run every command from there.
Full spec: `SPEC.md`. Voice framework: `VOICE.md` (mandatory, see below).

## Pipeline

| Stage | Command | Output |
|---|---|---|
| Brief | `scripts/brief.sh <slug> "<topic>"` | `output/<slug>/brief.md`, `meta.env` |
| Draft | `scripts/draft.sh <slug>` | `output/<slug>/draft.md`, `facts-draft.txt` |
| Humanize | `scripts/humanize.sh <slug> [passes=2]` | `output/<slug>/final.md`, `passes.log` |
| Score | `.venv/bin/python scripts/score.py <file>` | human score 0–100 |
| Facts | `python3 scripts/factcheck.py <draft.md> <final.md>` | OK / loss list |
| ZeroGPT | `scripts/check_zerogpt.sh <file>` | API result or manual steps |

Quick start:

```bash
cd <WORKSPACE_ROOT>/seo-copywriter-agent
scripts/brief.sh standing-desk "How to choose a standing desk"
scripts/draft.sh standing-desk
scripts/humanize.sh standing-desk 2
.venv/bin/python scripts/score.py output/standing-desk/final.md
python3 scripts/factcheck.py output/standing-desk/draft.md output/standing-desk/final.md
scripts/check_zerogpt.sh output/standing-desk/final.md
```

Env overrides: `WORD_COUNT` (default 1000), `GROQ_MODEL` (default
`openai/gpt-oss-120b`), `FALLBACK_MODEL`, `LLM_TEMP` (default 1.0).

## Voice: VOICE.md is the target, not "human in general"

**Before every draft or humanize pass, read `<WORKSPACE_ROOT>/seo-copywriter-agent/VOICE.md`.**
Every pass rewrites the text **toward that framework** — persona (§1), five voice
spectra (§2), countable style quotas (§3), signature moves (§4), rotation rules
(§5), test protocol (§6). "Sounds more natural" is not a pass; §3 quotas are the
acceptance checklist (sentence-length mix, paragraph shape, passive ≤ 10%, em
dashes ≤ 2/1000, first person caps, stop-list, banned shapes).

- Instantiate the slots (`{NICHE}`, `{YEARS}`, `{CONTEXT}`) in the brief, not per sentence.
- Keep a one-line rotation ledger per project (`article | opener | closer | signatures | idiom | number used`) and obey §5.4.
- The scripts do not embed VOICE.md: the operator loads it, steers the passes and
  checks the counts. If a prompt has a `{VOICE}` slot, pass `VOICE=@VOICE.md`.
- Reference output: `examples/voice-sample.md`.

## Anti-detection rules

- Hard stop-list: `data/cliches.txt` (also VOICE.md §3.7). Zero hits in the final.
- Vary sentence length on purpose: SD ≥ 8 words, at least one 3–5-word and one
  27–35-word sentence per 400 words, never four near-equal sentences in a row.
- Paragraphs 2–4 sentences, at most one 1-sentence paragraph per section; no two
  consecutive paragraphs with the same sentence count.
- Concrete numbers/units every ~150 words; a number without source and date is an
  opinion. No invented statistics, studies or quotes.
- One signature move per ~500 words (VOICE.md §4), at least two distinct types,
  never the same type twice in one article.
- Keep facts through every rewrite: numbers, units, dates, names and quotations
  must survive unchanged.

## Score gate

```bash
.venv/bin/python scripts/score.py output/<slug>/final.md           # text report
.venv/bin/python scripts/score.py output/<slug>/final.md --json    # machine
.venv/bin/python scripts/score.py --heuristic <file>               # no torch/model
```

- Local detector: RoBERTa-125M on CPU (`models/roberta-ai-detector`), chunked;
  `--threshold` default **80** (exit 1 below it), final target **≥ 90** (detector noise margin).
- `mode: heuristic` in `--json` means the model wasn't loaded — run
  `scripts/prefetch_model.py`, don't ship a heuristic-only verdict.
- Quota first, score second: a pass that raises the score but breaks a VOICE.md §3
  quota is reverted (VOICE.md §6.4).

## Fact check

`factcheck.py` compares multisets of numbers+units, dates, proper names and quoted
strings between draft and final. Exit **0 = OK**, **1 = something disappeared or
changed**. The final must be OK; review every warning about new numbers/names.
Product claims that were not in the draft must be verified against the client's
site — never invent specs, prices or model names.

## ZeroGPT (manual step without a key)

`scripts/check_zerogpt.sh [--strict] <file>`:

- `ZERO_GPT_API_KEY` set → POST to the ZeroGPT API, prints AI/Human percentages.
- Not set → prints step-by-step manual instructions (paste into zerogpt.com, 15k
  chars per check, split longer files). This is a **manual operator step**, not a
  failure; do not block the pipeline on it.
- `--strict` returns exit 1 when Human < 80%. Key lives only in the environment —
  never hardcode, print or commit it.

## Layout

`scripts/` (pipeline, `llm.sh`, `score.py`, `factcheck.py`, `check_zerogpt.sh`,
`prefetch_model.py`) · `prompts/` (brief, draft, humanize-1..3) · `data/cliches.txt` ·
`VOICE.md` · `examples/voice-sample.md` · `briefs/` input briefs · `output/<slug>/`
artifacts · `models/` local detector weights · `.venv/` torch+transformers.

Agent: `seo-copywriter` subagent (`/root/.config/opencode/agents/seo-copywriter.md`).
