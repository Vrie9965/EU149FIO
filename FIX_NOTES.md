# Feature pack v4.0 — the restructure: one registry-driven main runner

## The new architecture

```
.github/workflows/runner.yml      THE ONLY scheduled feature workflow
      │                           cron "23 9,21 * * *" (~06:23/18:23 JST)
      │                           + manual dispatch (feature: auto | <id>)
      ▼
scripts/runner.sh                 the main runner: weighted random pick
      │                           from the registry, avoid-repeat reroll,
      │                           trigger logging, run summary
      ▼
scripts/features/registry.conf    THE feature list (one line per feature)
      ├── tagger|1|1|...          → scripts/features/tagger.sh
      └── resharer|1|1|...        → scripts/features/resharer.sh

.github/workflows/tagger.yml      manual "run once" (no schedule)
.github/workflows/resharer.yml    manual "run once" (no schedule)

fb/features/                      all feature logs & state (was fb/surprise)
```

**Adding a feature #3**: write `scripts/features/<id>.sh` (contract in
`scripts/features/README.md`) and add one registry line. The next scheduled
run can pick it; no workflow edits needed. The runner prints the lottery
pool on every auto run, so new entries are visible in the logs.

## What was renamed (everything)

| old | new |
| --- | --- |
| `surprise.conf` | `features.conf` |
| `scripts/surprise_runner.sh` + `scripts/feature_runner.sh` | `scripts/runner.sh` (merged) |
| `scripts/features/booru_guess.sh` | `scripts/features/tagger.sh` |
| `scripts/features/random_reshare.sh` | `scripts/features/resharer.sh` |
| `.github/workflows/surprise.yml` | `.github/workflows/runner.yml` |
| `fb/surprise/` | `fb/features/` (starts fresh; old logs deleted) |
| `SURPRISE_PAGE_ID` / `SURPRISE_FBAPI_VER` / `SURPRISE_STATE_DIR` / `SURPRISE_REGISTRY` | `FEATURES_PAGE_ID` / `FEATURES_FBAPI_VER` / `FEATURES_STATE_DIR` / `FEATURES_REGISTRY` |
| `SURPRISE_FEATURE_ID` | `FEATURE_ID` |
| `FRMENV_SURPRISE_CHOICE` | `FRMENV_RUNNER_CHOICE` |
| feature id `booru_guess` | `tagger` |
| feature id `random_reshare` | `resharer` |

Kept on purpose: `BG_*` config knobs, `booru_tagger.py`,
`booru_roster.conf` — these ARE the booru/WD14 tagging internals (that is
their job), and `scripts/reshare_random.sh` stays as the dormant retired
ancestor of the resharer. `RESARE_*`/`RESHARE_*` vars never existed.

## Repo checker recalibrated

`checkermain.sh` gains a `features_check` section (rendered into the same
Repo Check table): `features.conf`, `scripts/runner.sh`, the registry
(every **enabled** feature must have its script; a registry with zero
enabled features goes red), and the three feature workflows
(`runner.yml`, `resharer.yml`, `tagger.yml`). Nothing was removed from the
old checks — the frame engine (the main purpose of this repo) is checked
exactly as before. `.github/workflows/repo-checker.yml` now also
re-checks on changes to `scripts/**`, `**.py`, `features.conf` and the
workflow files themselves, not just `**.sh`.

Note: the repo checker gates the frame engine (bot_runner reads its last
conclusion), so `features_check` only goes red when the scheduled feature
runner would actually break at runtime.

## Schedules

- `runner.yml`: `23 9,21 * * *` UTC — the only feature cron. Minute 23
  instead of 0 dodges GitHub's most contended cron slot (dropped/delayed
  runs). Manual dispatch: type `auto` (default) or a feature id, plus an
  optional dry-run toggle.
- `tagger.yml` / `resharer.yml`: `workflow_dispatch` ONLY — no schedule.
- `reshare.yml` (the old 6x/day legacy reshare, still live until now) is
  parked as `reshare.yml.disabled` — hidden from the Actions tab, cron
  gone, restorable by renaming the file back.
- `recover_workflow.yml` is parked as `recover_workflow.yml.disabled` for
  the same reason (hidden, kept, restorable).
- The frame engine chain (`process.yml` every 4h → `bot_runner.yml`) is
  untouched.

## Runner behavior (v3.4 features carried over)

- Every run logs its trigger into the committed
  `fb/features/runner.log`: `[i] run trigger: schedule` vs
  `workflow_dispatch by <name>` — scheduled vs manual is visible forever.
- Avoid-repeat reroll explains itself in the log.
- Manual choices are validated against the registry: unknown id → FATAL
  listing valid ids; disabled id → FATAL with the fix.
- `RUNNER_PICK_ONLY=1` resolves a choice without executing (used by the
  test suite's 60-draw lottery fairness check, T9b).

## How to apply

```bash
git apply features_v4.patch      # verified against master ac122d1
```

or web-edit: create the new files, delete the old ones exactly as listed
in the table above (including `git mv`-style renames for the two parked
workflows), and delete `fb/surprise/`. Then run the repo checker once
(Actions > Repo Checker > Run workflow) — it should come back green with
the new feature rows, and the next `runner.yml` slot (06:23 / 18:23 JST)
starts using the registry.

## History

- v3.4 — run forensics: trigger logging, visible reroll, off-peak cron
  minute, pick-only mode + T9b fairness test.
- v3.3 — candidate selection: keep the frames with people (5 candidates
  examined, characterless ones dropped, "no wife" fallback, dry-run
  sample).
- v3.2 — the 1.2 GB model moved out of the repo (HOME cache + CI cache).
- v3.1 — tagger model switched to wd-eva02-large-tagger-v3, WD14
  confidence thresholds tuned.
- v3.0 — WD14 character detection + cast-name captions.
