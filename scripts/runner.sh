#!/bin/bash
# ############################################ #
#  EU149FIO feature runner (the main runner)    #
# ############################################ #
# Runs ONE feature per invocation:
#   - Scheduled (runner.yml cron, 2x/day): FRMENV_RUNNER_CHOICE=auto
#     -> weighted random pick from scripts/features/registry.conf
#   - Manual (runner.yml / resharer.yml / tagger.yml "Run workflow"):
#     a fixed feature id, or "auto".
#
# The registry (scripts/features/registry.conf) is the single list of
# features. To add a new one: drop scripts/features/<id>.sh in place and
# add one line to the registry - the runner picks it up automatically.
#
# Fully separate from the frame engine (frame_main.sh / main.sh).
#
# Exit codes: 0 = a feature posted (or a dry-run skip); 3 = nothing was
# posted, so the run deliberately shows FAILED (red) instead of silently
# succeeding; other non-zero = failure.

set -u

CHOICE="${FRMENV_RUNNER_CHOICE:-auto}"

# Where did this run come from? (schedule vs manual dispatch vs local shell)
# GITHUB_EVENT_NAME / GITHUB_ACTOR are set automatically inside Actions and
# empty elsewhere, so the committed runner.log always shows the trigger and
# you can tell scheduled runs apart from "Run workflow" button runs.
trigger="${GITHUB_EVENT_NAME:-manual/local}"
[[ -n "${GITHUB_ACTOR:-}" ]] && trigger="${trigger} by ${GITHUB_ACTOR}"
printf '[i] run trigger: %s\n' "${trigger}"

# --- load + export the feature config so features inherit it ---
[[ -f ./features.conf ]] || {
	printf '[FATAL] features.conf not found - run this script from the repo root\n' >&2
	exit 1
}
set -a
. ./features.conf
set +a

. scripts/features/lib.sh

feature_depcheck bash curl jq || exit 1

STATE_DIR="${FEATURES_STATE_DIR:-fb/features}"
REGISTRY="${FEATURES_REGISTRY:-scripts/features/registry.conf}"
mkdir -p "${STATE_DIR}"

# --- build the weighted pool of enabled features from the registry ---
declare -a POOL_IDS=()
# shellcheck disable=SC2034  # fdesc is the human-readable registry column
while IFS='|' read -r fid fen fw fdesc; do
	[[ "${fid}" =~ ^[A-Za-z0-9_]+$ ]] || continue              # comments / blank lines
	[[ "${fen}" = "1" ]] || continue                           # disabled
	[[ "${fw}" =~ ^[0-9]+$ ]] || fw=1
	(( fw < 1 )) && fw=1
	if [[ ! -e "scripts/features/${fid}.sh" ]]; then
		printf '[WARN] registry lists "%s" but scripts/features/%s.sh is missing; skipping\n' "${fid}" "${fid}" >&2
		continue
	fi
	for ((w = 0; w < fw; w++)); do POOL_IDS+=("${fid}"); done
done < "${REGISTRY}"

# --- resolve which feature runs ---
picked=""
case "${CHOICE}" in
	auto)
		if (( ${#POOL_IDS[@]} == 0 )); then
			printf '[FATAL] no enabled features found in %s\n' "${REGISTRY}" >&2
			exit 1
		fi
		printf '[i] runner choice: auto (weighted lottery from %s)\n' "${REGISTRY}"
		printf '[i] lottery pool: %s\n' "$(printf '%s ' "${POOL_IDS[@]}" | sed 's/ $//')"
		last="$(cat "${STATE_DIR}/last_feature.txt" 2>/dev/null || true)"
		picked="${POOL_IDS[RANDOM % ${#POOL_IDS[@]}]}"
		# avoid running the same feature back-to-back (one reroll)
		if [[ "${RUNNER_AVOID_REPEAT:-1}" = "1" && -n "${last}" && "${picked}" = "${last}" && ${#POOL_IDS[@]} -gt 1 ]]; then
			printf '[i] auto: drew %s again (last run was %s) - one reroll (RUNNER_AVOID_REPEAT)\n' "${picked}" "${last}"
			picked="${POOL_IDS[RANDOM % ${#POOL_IDS[@]}]}"
		fi
		;;
	[A-Za-z0-9_]*)
		picked="${CHOICE}"
		# a manually chosen feature must be in the registry and enabled
		if grep -E "^${picked}\|" "${REGISTRY}" >/dev/null 2>&1; then
			if ! grep -E "^${picked}\|1\|" "${REGISTRY}" >/dev/null 2>&1; then
				printf '[FATAL] feature "%s" is disabled in %s (set enabled=1 to run it)\n' "${picked}" "${REGISTRY}" >&2
				exit 1
			fi
			if [[ ! -e "scripts/features/${picked}.sh" ]]; then
				printf '[FATAL] registry enables "%s" but scripts/features/%s.sh is missing\n' "${picked}" "${picked}" >&2
				exit 1
			fi
		else
			printf '[FATAL] feature "%s" is not in %s - add a line "%s|1|1|description" there (registry ids: %s)\n' \
				"${picked}" "${REGISTRY}" "${picked}" "$(grep -E '^[A-Za-z0-9_]+\|' "${REGISTRY}" 2>/dev/null | cut -d'|' -f1 | tr '\n' ' ' || printf 'none')" >&2
			exit 1
		fi
		printf '[i] runner choice: %s (manually selected)\n' "${picked}"
		;;
	*)
		printf '[FATAL] unknown feature choice "%s" (use: auto, or a feature id from %s)\n' "${CHOICE}" "${REGISTRY}" >&2
		exit 1
		;;
esac

printf '[i] feature runner picked: %s\n' "${picked}"

# RUNNER_PICK_ONLY=1: resolve the choice and exit without executing any
# feature - used by the test suite to prove the lottery is fair.
if [[ "${RUNNER_PICK_ONLY:-0}" = "1" ]]; then
	exit 0
fi

# --- execute the feature (isolated child process) ---
export FEATURE_ID="${picked}"
export FEATURES_STATE_DIR="${STATE_DIR}"

rc=0
bash "scripts/features/${picked}.sh" || rc=$?

printf '%s' "${picked}" > "${STATE_DIR}/last_feature.txt"

# --- log the outcome (runner entries go to runner.log) ---
FEATURE_ID="runner"
summary=""
dry_note=""
[[ "${FRMENV_DRY_RUN:-0}" = "1" ]] && dry_note=" (dry run - nothing is ever posted)"
case "${rc}" in
	0) feature_log '√' "feature=${picked} exit=0${dry_note}"
	   summary="**posted**${dry_note} - \`${picked}\` finished successfully" ;;
	3) feature_log 'S' "feature=${picked} exit=3 (skipped, nothing posted)${dry_note}"
	   summary="**skipped** - nothing was posted this slot${dry_note}. Reason: \`${STATE_DIR}/${picked}.log\`"
	   if [[ "${FRMENV_DRY_RUN:-0}" = "1" ]]; then
	       rc=0 # a dry run never posts by definition - stay green
	   else
	       rc=3 # a real slot with nothing posted = failed run (red), so it gets seen
	   fi
	   ;;
	*) feature_log 'x' "feature=${picked} exit=${rc}"
	   summary="**failed** - \`${picked}\` exited with code ${rc}. See the step log and \`${STATE_DIR}/${picked}.log\`" ;;
esac

# --- visible outcome on the Actions run page (no-op outside Actions) ---
if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
	{
		printf '## Feature run\n\n'
		printf 'feature: `%s`\n\nresult: %s\n' "${picked}" "${summary}"
	} >> "${GITHUB_STEP_SUMMARY}" 2>/dev/null || :
fi

exit "${rc}"
