# Feature runner system

A small, modular event system for the page: **twice a day** (around 6am &
6pm JST) the main runner picks **one feature at random** from a registry
and lets it post. The frame-posting engine (`frame_main.sh` / `config.conf`)
is untouched — this system is fully separate and only reads the page's
posting history.

```
.github/workflows/runner.yml         cron "23 9,21 * * *" (= ~06:23/18:23 JST)
        │                            (the ONLY scheduled feature workflow)
        ▼
scripts/runner.sh                    picks ONE feature from the registry
        │   sources features.conf
        ▼
scripts/features/registry.conf       the feature list (pipe-separated)
        │
        ├── scripts/features/tagger.sh      feature: WD14 image tagger + cast names
        │       └── booru_tagger.py (WD14 ONNX)  + booru_roster.conf (cast map)
        └── scripts/features/resharer.sh    feature: random old-frame reshare

.github/workflows/resharer.yml       manual "run once" for the resharer
.github/workflows/tagger.yml         manual "run once" for the tagger

fb/features/                         all logs & state, committed back by CI
```

## The registry (the feature list)

`scripts/features/registry.conf`, one feature per line:

```
feature_id|enabled|weight|description
tagger|1|1|Download a random past frame, detect the U149 cast...
resharer|1|1|Reshare a random old frame post...
```

- `enabled`: `1` = eligible, `0` = temporarily retired.
- `weight`: positive integer. Weight `2` is picked twice as often as `1`.
  Keep everything at `1` for a uniform lottery.
- The runner avoids running the same feature twice in a row (one reroll,
  see `RUNNER_AVOID_REPEAT` in `features.conf`).

**Adding a feature later**: write `scripts/features/<id>.sh` following the
contract below, then add one line to the registry. Nothing else changes —
the next scheduled run can already pick it, and it appears in the lottery
pool the runner prints on every auto run.

## Feature contract

Every feature script:

- is executed from the repo root with the environment already populated
  (`FRMENV_FBTOKEN`, `FRMENV_API_ORIGIN`, `FEATURES_*`, `BG_*`, …);
- posts to Facebook itself (via `curl` + Graph API);
- appends its own history to `fb/features/<feature_id>.log` using
  `feature_log` from `scripts/features/lib.sh`;
- keeps its "already used" state under `fb/features/<feature_id>/`;
- exits `0` when it posted, `1` on error, `3` when it deliberately skipped
  (runner treats `3` as "nothing posted this slot" and stays green in a
  dry run, red otherwise);
- never touches the frame engine or other features' state.

Shared helpers live in `scripts/features/lib.sh` (dependency check, logging,
and `pick_candidate` — a random-line picker with exact-match no-repeat
exclusion that automatically restarts the tour once the archive is used up).

## Configuration

All knobs live in **`features.conf`** (repo root) — see the comments there.
Env vars set before calling the runner (e.g. from CI) pass through to
features; secrets like the Facebook token are **not** stored here.

## Local testing (no token needed)

```bash
# full pipeline dry-run: picks a feature, tags the sample image, prints
# what WOULD be posted. Nothing touches Facebook, nothing marks state.
FRMENV_DRY_RUN=1 bash scripts/runner.sh

# tagger directly on any image:
python3 scripts/features/booru_tagger.py --image frame_1974.jpg \
    --model-dir "${HOME}/.cache/wd14-model" \
    --model-repo SmilingWolf/wd-eva02-large-tagger-v3
```

The first tagger run downloads the model (~1.3 GB for the default
`wd-eva02-large-tagger-v3`) into `${HOME}/.cache/wd14-model/` (outside the
repo). CI caches it between runs.

## CI notes

- The **only scheduled feature workflow** is `runner.yml` (`23 9,21 * * *`
  UTC ≈ 06:23 / 18:23 JST). `resharer.yml` and `tagger.yml` are manual
  "run once" buttons with no schedule. Shift the two hour numbers in
  `runner.yml` if your audience lives elsewhere. Scheduled runs can drift
  a few minutes past the scheduled time — normal for GitHub Actions.
- Required secret: `TOK_FB` (same one the frame engine uses; needs
  `pages_manage_posts`, `pages_read_engagement`, `pages_show_list`).
- After every run the workflow commits `fb/features/**` back (featured
  lists, logs) so nothing ever repeats across runs.
- Manual runs have a **dry_run** boolean input — trigger it first to
  smoke-test the whole pipeline without posting.
- Every run logs its trigger into `fb/features/runner.log`
  (`[i] run trigger: schedule` vs `workflow_dispatch by <name>`), so the
  committed history always shows which runs were scheduled and which were
  manual.

## Removed / replaced

- `scripts/reshare_random.sh` → replaced by `scripts/features/resharer.sh`
  (same output format, no hardcoded page id, no-repeat tour of the archive).
  The old 6x/day `reshare.yml` workflow is parked as
  `reshare.yml.disabled` (hidden from the Actions tab; rename it back to
  restore it) — the resharer now happens only when the runner picks it.
- `scripts/surprise_runner.sh` / `scripts/feature_runner.sh` → merged into
  `scripts/runner.sh` (registry-weighted lottery + trigger logging +
  explicit-choice validation).
