# INTERVIEW — Questions for you

## (from epic-app-store-ios-release, 2026-12-11) Deploy approval: add a real gate, or make the comments honest? — blocks `dgate1`

`ci.yml:8-10` and `force-deploy.yml:11-13` say "nothing reaches AWS without approval", but the `production` environment has **0 protection rules**. The five deploy jobs run on every push to `main` with no approval. Adding a reviewer to `production` would stall `deploy-freshness` (MANUAL.md § "Re-check the `production` environment…").

**Options:**
- A — a new deploy environment with you as required reviewer; `production` stays ungated for `deploy-freshness`. Every merge to `main` then waits for your click before AWS.
- B — keep deploys unattended (today's real behaviour) and correct every comment to say so.

**Recommendation:** B, unless you want to approve every deploy. Today's behaviour is B, the App Store release adds several backend deploys, and A puts you on the critical path of each one. Either way, `dgate1` adds a CI check so comments cannot drift from the API again.

- [ ] Pick A or B.

## (from epic-app-store-ios-release, 2026-12-11) Which email is public on the App Store listing and policy pages?

Every page (`/privacy`, `/support`, `/terms`) and the App Store support contact will show it. Today it is `leonid@ac93.org` (locked in the android epics).

**Options:** keep `leonid@ac93.org` / create an alias (e.g. `support@palateful.app`) that forwards to you.
**Recommendation:** an alias. It is public for the life of the listing, and it can be re-routed without republishing anything.

- [x] Pick one before `stweb1` merges. — **Leo, 2026-12-11: alias `support@palateful.app`.** `stweb1` switches the pages and the `ANDROID.md` pin. palateful.app had no MX records (`dig MX`, 2026-12-11), so the alias bounces until Email Routing is on: see `MANUAL.md`.

## (from ugcrb1, 2026-12-11) Block: two follow-ups the story did not need to decide — neither blocks the App Store submission

`ugcrb1` ships a block that refuses every send path in both directions, hides each user from the other's search, removes their friendship, and leaves shared spaces (books, lists, calendars, meal events) unchanged — the spec's decision; see `docs/BLOCK_AND_REPORT.md`.

1. **Activity inside a shared space still notifies across a block.** If both belong to a book, the blocked user adding a recipe or note, forking, or cooking still pushes to the blocker until one of them leaves. Options: leave as is (leaving the space is the remedy) / mute pushes between a blocked pair everywhere (touches every notification helper; a new story).
   **Recommendation:** leave as is for v1 — the blocker has a one-tap remedy, and Apple 1.2 asks for the ability to block, not for shared spaces to dissolve.
2. **Blocks are rate-limited to 20 per rolling 24h** (the spec: "match the friend-request endpoint"). Someone targeted by many accounts at once would hit it. Options: keep / exempt blocks (keep the limit on reports only).
   **Recommendation:** exempt blocks — a block is defensive and cheap, and the limit protects nobody.

- [ ] Shared-space activity: leave / mute.
- [ ] Block rate limit: keep / exempt.

## (imported from BUGS.md) RDS Performance Insights — keep paying or switch off? Decide before 2026-10-08

Performance Insights on `palateful-db-prod` exits its free tier around 2026-10-08 (day 170).

**Options:**
- Keep it (~$2/mo, stays under NFR29's $50 cap) — retains the query-level perf history that `analyze_latency.py` baselines complement.
- Toggle `performance_insights_enabled=false` in `terraform/modules/rds/main.tf` before the date — zero cost, lose PI dashboards.

**Recommendation:** keep it; $2/mo is well inside the cost cap and the perf epics lean on query-level visibility.

- [ ] Decide keep vs disable before 2026-10-08.


## (from /devx-init) Stack: which language for the first dev story?

Empty repo — no stack file detected. The first slice's spec needs a primary
language so language_runners + lint/test commands can be wired up.

**Options:** TypeScript / Python / Rust / Go / Flutter / other.
**Recommendation:** TypeScript (default for the first dev story unless you
say otherwise — broadest tooling, fastest iteration).

- [ ] Pick a primary language for the first dev story.

## (from /devx-init) CI: when should GitHub Actions run?

`.github/workflows/devx-ci.yml` was just scaffolded. It needs trigger filters.

**Options:**
- on PR + push to main (default, runs every change before merge)
- on push only (cheaper; PRs go through review without CI)
- on schedule + on PR (nightly + per-PR)

**Recommendation:** on PR + push to main.

- [ ] Confirm CI trigger filters.

## (from /devx-init) Browser harness — Playwright, Cypress, or none?

If the first slice has any UI, this gates Layer-1 (scripted) browser tests.
If it's pure CLI / API, pick none — devx will skip browser harness setup.

**Options:** Playwright (default) / Cypress / none.
**Recommendation:** Playwright (covers Chromium + WebKit + Firefox in one run).

- [ ] Pick a browser harness (or `none`).

## (from devx init) Init halt bypassed non-interactively: uncommitted-changes <!-- devx:init-defaults:halt-uncommitted-changes -->

Non-interactive scaffold took a default: proceeded anyway (non-interactive runs can't answer the interactive menu).
Why it needs you: uncommitted changes detected — choose how to handle them before init proceeds.

- [ ] Confirm or replace this default.

## (from devx init) First slice — what's the smallest demo that matters? <!-- devx:init-defaults:n2 -->

Non-interactive scaffold took a default: placeholder ("Scaffolded non-interactively — pick the smallest demo that matters (see INTERVIEW.md).").
Why it needs you: the first slice is a product decision no repo probe can make.

- [ ] Confirm or replace this default.

## (from devx init) Who's it for? <!-- devx:init-defaults:n3 -->

Non-interactive scaffold took a default: "you propose" — devx drafted the persona panel under focus-group/.
Why it needs you: audience is a product decision; review the proposed panel.

- [ ] Confirm or replace this default.

## (from devx init) Project shape — empty-dream, bootstrapped-rewriting, mature-refactor-and-add, mature-yolo-rewrites, or production-careful? <!-- devx:init-defaults:n6 -->

Non-interactive scaffold took a default: mature-refactor-and-add.
Why it needs you: repo state was ambiguous (no tests+tags signal); confirm the project shape.

- [ ] Confirm or replace this default.

## (from devx init) Real users today, or pre-launch? <!-- devx:init-defaults:n7 -->

Non-interactive scaffold took a default: YOLO.
Why it needs you: no real-user signal detected; YOLO is the pre-launch default — bump the mode when users arrive.

- [ ] Confirm or replace this default.
