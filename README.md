# agent-stack-skills

Skills for [OpenCode](https://opencode.ai) agents — field notes from running a
personal agent stack in production: Sail Sailboxes, OpenCode (server + agents +
subagents), two-layer memory (SQLite journal + Graphiti/FalkorDB), and an
orchestrator → architect → workers → QA pipeline.

These are the *shareable* part of that experience: procedures, contracts and
pitfalls that generalise. Everything that describes a specific installation —
box IDs, egress policies, domains, accounts, project names, workspace paths,
conversation history, graph memory — stays out of this repo by design. See the
first skill in the list, [`instance-vs-deliverable`](instance-vs-deliverable/SKILL.md),
which is the rule this repository itself is built by.

Skills are written mostly in Russian (the working language of the original
stack); code, commands and file names are language-neutral.

Total: 11 skills. Per-skill descriptions and scopes: [INDEX.md](INDEX.md)
(generated from frontmatter — do not edit by hand).

Start with [`PRINCIPLES.md`](PRINCIPLES.md) — the one-page rulebook the skills
expand on: instance vs deliverable, starter kits, orchestration, project docs
(SPEC / DOCS / AGENTS / README), secrets hygiene.

## What is here

| Area | Skills |
|---|---|
| Infrastructure | `sail-opencode-stack` (a clean, deployable OpenCode stack template on Sail), `sailboxes` (Sailbox lifecycle via HTTPS API), `sail-research` (Sail Research as an OpenCode provider), `graphiti-extractor-debug` (background memory extraction: plugin → graphiti-mcp → FalkorDB), `google-docs-read` |
| Process | `instance-vs-deliverable` (instance vs deliverable boundary), `starter-kits` (build products from starters, not from scratch), `subagent-status` |
| Coding | `css-token-unit-pitfall`, `js-first-call-perf` |
| Content | `seo-copywriter` (EN SEO pipeline: brief → draft → humanize → score → fact-check) |

## What is deliberately absent

- No box/policy/account IDs, domains, keys or `.env` values.
- No private kit fleet, no client projects, no per-project scripts.
- No conversation history or memory graph dumps.
- No vendored third-party skill packs — this repo is only original material.

If you fork this for your own instance, keep the same rule: form here, values in
your instance.

## Install

```bash
git clone https://github.com/Take-the-Space/agent-stack-skills.git
cp -r agent-stack-skills/<skill> ~/.config/opencode/skills/
# or all at once:
cp -r agent-stack-skills/* ~/.config/opencode/skills/
```

Skills are picked up on the next OpenCode start; the model decides when to load
one from its `description` frontmatter field.

After editing any `SKILL.md`, regenerate the index:

```bash
python3 scripts/build_index.py   # → INDEX.md
```

## Frontmatter conventions

```yaml
---
name: <dir-name>
description: <what it does + when to use it; this is what the model matches>
scope: coding | workflow | infra | content
---
```

`scope` tells the orchestrator which workers may load the skill: coding workers
load `coding`, content workers load `content`, while `workflow` and `infra`
skills are owner/orchestrator-facing. `disable-model-invocation: true` marks
skills meant to be triggered explicitly only.

## License

MIT — see [LICENSE](LICENSE).
