# Development principles

A short, opinionated rulebook for building products with an AI-agent pipeline
(orchestrator → architect → workers → QA) and a two-class artifact hygiene
model. Written for the agent stack in this repo; procedures live in the
skills, this file is the map.

These principles are **shareable** (form and contracts only). Anything that
describes a concrete installation — IDs, domains, accounts, keys, project
names, workspace paths, conversation history — belongs to that installation
and never to this file. See [`instance-vs-deliverable`](instance-vs-deliverable/SKILL.md).

---

## 1. Instance vs deliverable — the base principle

Every artifact has exactly one class: it is either **about our instance** or
**for others**.

**Instance (ours).** Anything describing a concrete installation and its
owner: box/policy IDs, domains and URLs, accounts and organizations, keys and
passwords, project names and workspace paths, conversation history, journal,
memory graph, personal skills, the project registry, correspondence and
preferences. An instance is not moved, not published, not copied — it lives
in place and dies with it.

**Deliverable (for others).** Stack templates, starter kits, skills, public or
client repositories, demos, instructions, example configs, prompt skeletons.
Only contracts, structure and procedures: placeholders (`<BOX_ID>`,
`<WORKSPACE_ROOT>`, `<GROUP_ID>`, `PASTE_*`, `CHANGE_ME_*`) instead of values.

Formula: **form in the deliverable, values in the instance.**

Consequences:

1. The deliverable contains nothing of ours: no IDs, domains, accounts, client
   or personal project names, no traces of history. Examples are explicitly
   fictional.
2. The instance is not edited "through" the deliverable, and vice versa.
   Template edits go to the template repo, then roll out to the instance;
   instance edits do not automatically become a template. Public and private
   copies of a skill are consciously diverged copies, not mirrors: edit public
   in the public repo, private in the private one.
3. Placeholders are declared: a template lists its substitutions and has a
   README line saying what to fill at deploy time. Otherwise it is not "clean",
   it is unfinished.
4. The artifact is labelled: a README/SKILL.md header shows whether it is a
   template or an instance; deliverables list what they deliberately do not
   contain.
5. Third-party code (vendored/public packages) inside a template is left as
   is — its author, its signature; the leak audit does not apply to it, and it
   is not silently forked.
6. The deliverable never overwrites the instance: rolling a template/profile
   onto a live box is done with a backup and only when no work is active;
   memory, history and projects are never part of a rollout.
7. The boundary is written into the project's `SPEC.md` whenever the product
   is for others: what is instance config (env/secrets/brand/domains/IDs), what
   is the reusable part (kit/package with no values of ours), what is internal
   and never leaves.

**Leak audit before any handover** — run over the deliverable directory and
expect empty output (vendored subdirectories excluded, see consequence 5):

```bash
grep -rniE 'sb_[0-9a-f]{6}|ep_[0-9a-f]{6}|Bearer [A-Za-z0-9_-]{20,}|eyJ[A-Za-z0-9_-]{20,}' .
grep -rniE '<your-domain>|<your-account>|<your-org>|/root/<your-path>' .
grep -rn 'PASTE_\|CHANGE_ME_' .   # expected: placeholder declarations only
```

Plus eyes: project names, box names, private URLs, screenshots with data,
fresh `git log -p` (a secret in history is not cured by deleting the file —
rotation is required).

**Where artifacts live.** Instance artifacts (ours) are stored in the
**owner's personal private repositories**. Deliverables (for others) are
stored in the **organization's private repositories**; a repository is made
public only by an explicit decision. Starter kits live in the organization as
private repositories too.

Working in this repo:

| Repo | Class | Notes |
|---|---|---|
| [`agent-stack-skills`](https://github.com/Take-the-Space/agent-stack-skills) | deliverable (public) | anonymised skills + this file + LICENSE |
| `opencode-skills` (personal, private) | instance | the full skill set with real paths and kits; `INDEX.md`/`README.md` generated from frontmatter |

---

## 2. Starter kits

Skill: [`starter-kits`](starter-kits/SKILL.md).

1. **A product does not start from scratch.** A typical product (site, app,
   mini app, game, bot) starts from the matching starter kit.
2. **Kit ≠ instance.** The kit holds no domain, brand, copyright or foreign
   assets — only contracts, domain logic, client, templates, admin, seed. The
   instance holds config, brand, content, its own pages.
3. **The instance tracks the kit as upstream**: `git remote add kit <url>`,
   then periodically `git merge kit/main`.
4. **One fact, one place.** Shared logic lives in the kit's `packages/*`;
   the instance keeps brand, content and thin glue. If something is duplicated
   across two instances, its home is the kit.
5. **New product type with a repeating base → kit first, instances after.**
6. **No kit — grow the fleet.** Reusable parts (payments, auth, mini-app
   plumbing, checkpoints, retries, integrations) are isolated cleanly:
   `packages/*` without brand or secrets, contract separate from
   implementation; at the end of the project propose promoting them to a new
   kit. "Rule of three": do not abstract after the first occurrence, but note
   the candidate; after the second, a kit is mandatory.
7. **Freshness check before start:** `gh repo view <kit> --json
   pushedAt,updatedAt,openIssues`. Newer than 3 months — use as is; older —
   tell the user and propose refreshing the kit with improvements from recent
   instances first. The report always names the kit's last commit date.
8. **Start from a kit:** `gh repo clone <kit> <product>`, reset history
   (`rm -rf .git && git init && git commit -m "init from kit"`), then
   `git remote add kit <url>`. `degit` does not work for private kits.

Pitfalls: template rot (a kit that no new instance builds from goes stale;
cured by back-merges into the kit), painful `git merge kit/main` in a diverged
instance (cured by thin glue and `packages/*`), GPL dependencies (e.g.
chessground/chessops — GPLv3; pin in the kit README), secrets or external
domains in a kit (check at creation).

---

## 3. Orchestration

Roles (prompts live with the agent config, one file per role):

- **Assistant** — orchestrator: confirms the intent in 1–3 sentences, hands the
  architect a complete brief (goal, requirements, constraints, acceptance
  criteria, project folder), keeps the user posted after major steps, gives
  the final summary. Does not write code itself.
- **Architect** — decomposition, writes `SPEC.md` and the doc skeleton
  (`AGENTS.md`, `README.md`), runs workers via the CLI, runs build/tests,
  triggers QA at milestones, returns the final report.
- **Worker** — one task strictly by the spec, never touches files of other
  tasks.
- **QA** — builds, runs tests, walks the acceptance criteria, fixes what it
  finds, runs the security contour, maintains `DOCS.md`, updates `AGENTS.md`.

Rules: a worker stuck twice in a row means simplify or change
approach; when code diverges from `AGENTS.md`, fix the map; commits are
logical atoms; doubts go into the report instead of silently widening the
scope. QA model tier follows risk (high for money/billing, auth, public
endpoints, DB migrations, security-sensitive code, merging large branches).

---

## 4. Project documentation: SPEC / DOCS / AGENTS / README

One fact, one place: project-level facts live in `AGENTS.md`, the progress of
a concrete task in `DOCS.md`, human-facing description in `README.md`.

- **`SPEC.md`** — the current task: goal, architecture, tickets T1..Tn,
  acceptance criteria, the instance↔deliverable boundary. Written by the
  architect; source of truth for every worker; not polluted with task history.
- **`DOCS.md`** — the task log: what changed, how it was verified (real
  commands and output), risks. Written by QA.
- **`AGENTS.md`** — the project map for a cold-start agent: stack, structure,
  run commands, deploy, URLs, invariants, pitfalls. Short (< 150 lines),
  index-like, pointing to SPEC/DOCS/docs. Workers get it automatically before
  their first prompt; the architect reconciles it after every task.
- **`README.md`** — for humans: what the product is, how to run it.

Documentation status across the matrix (README, SPEC, AGENTS.md, DOCS.md) is
part of the QA verdict, on par with security.

---

## 5. Secrets and hygiene

- Org secrets are injected at egress and never stored on the box; secret
  values are never echoed in replies or written to files.
- Code reads secrets from env or a secret manager only; `.env` is in
  `.gitignore`; examples and kits contain placeholders (`<TOKEN>`, `your-...`).
- A secret committed to git history means rotation is required: deleting the
  commit does not cure it.
- Public surfaces: auth on mutations and personal reads; no secrets or PII in
  replies, errors, stack traces or logs; webhook signatures verified; repeated
  calls idempotent.

---

## 6. Deployment and hosting

1. **Default deployment is the standard pipeline:** code on GitHub, CI/CD via
   GitHub Actions, production on Cloudflare (Workers/Pages, D1, R2, KV),
   edge functions. Every new project starts with this pipeline unless stated
   otherwise.
2. **Exception — projects targeting Russia.** If the product targets users
   in Russia (blockings, payments, personal-data laws), production runs on
   a Russian stack: hosting/servers inside Russia, domestic replacements for
   unavailable services. Mapping: Supabase → **PocketBase** (or Postgres on a
   Russian host), Vercel/Cloudflare → Russian hosting, foreign SaaS
   (payments, email, analytics) → RU-available analogues. Fix the hosting
   choice in `SPEC.md`/`AGENTS.md`.
3. **Development and testing always use the default pipeline, even for
   RU-targeted projects.** GitHub for code and CI, Cloudflare (preview
   environments, D1, etc.) for dev stands. Services blocked in Russia do not
   get in the way during development; the stack swap applies to production
   only.
4. **Environment split is documented:** in the project's `AGENTS.md` — what
   runs where (dev/test on the default pipeline, prod per §1 or §2) and which
   env vars/secrets differ per environment. Keep DB migrations portable where
   possible so a pipeline swap does not break the schema.
5. **First production deploy of a RU-targeted project is verified by hand:**
   reachability from Russia, TLS, domain in a RU zone, working
   payments/notifications — per the QA checklist.

---

## 7. Rules about rules

1. **Never invent success.** Every claim in a report — readiness, result,
   verification — is backed by real command output. "It should work" is not a
   claim.
2. **Exceptions are written down.** A rule may be broken deliberately, but
   only with a note in `SPEC.md`/`DOCS.md` (why, and what instead); a silent
   violation is not an exception, it is drift.
