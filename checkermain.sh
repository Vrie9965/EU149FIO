#!/bin/bash
#
# check if all req. was provided in your repository for preparing frames to avoid errors

# import config
. config.conf
. secret.sh

FRMENV_FBTOKEN="${1:-${FRMENV_FBTOKEN}}"
FRMENV_GIFTOKEN="${2:-${FRMENV_GIFTOKEN}}"

format_noerr(){ printf '$\\fbox{\\color{#126329}\\textsf{\\normalsize  \\&#x2611; \\kern{0.2cm}\\small  %s  }}$' "${*}" ;}
format_err(){ printf '$\\fbox{\\color{#82061E}\\textsf{\\normalsize  \\&#x26A0; \\kern{0.2cm}\\small  %s  }}$' "${*}" ;} 
format_table(){ printf '| \x60%s\x60 | %s |\n' "${1}" "${2}" ;}

# Append Header
printf '<h1 align="center">%s</h1>\n<p align="center">%s</p>\n<div align="center">\n' "Repo Check" "This is where you can check whether it's all prepared or not"
printf '\n\n| %s | %s |\n| ---- | ---- |\n' "Variable/Object" "State"

checkif(){
	for i; do
		if [[ -z "${!i}" ]]; then
			format_table "${i}" "$(format_err "Variable is empty")" && err_state="1"
			printf '\e[31mERROR\e[0m - %s\n' "Variable is empty" >&2
		else
			format_table "${i}" "$(format_noerr "Passed")"
		fi
	done
}

features_check(){
	# integrity of the feature runner system (scripts/runner.sh +
	# scripts/features/*) - the scheduled feature runner and the manual
	# tagger/resharer workflows depend on all of this being in place.
	# Fatal (goes red) only when the scheduled runner would break at
	# runtime; workflow-file presence rows are fatal too, since all three
	# are part of the designed system.
	if [[ ! -f features.conf ]]; then
		format_table "features.conf" "$(format_err "File not found")" && err_state="1"
		printf '\e[31mERROR\e[0m - %s\n' "features.conf not found" >&2
		return
	fi
	format_table "features.conf" "$(format_noerr "Passed")"
	if [[ ! -e scripts/runner.sh ]]; then
		format_table "scripts/runner.sh" "$(format_err "File not found")" && err_state="1"
		printf '\e[31mERROR\e[0m - %s\n' "scripts/runner.sh not found" >&2
	else
		format_table "scripts/runner.sh" "$(format_noerr "Passed")"
	fi
	local fid fen fw fdesc enabled_count="0"
	if [[ ! -f scripts/features/registry.conf ]]; then
		format_table "feature registry" "$(format_err "File not found")" && err_state="1"
		printf '\e[31mERROR\e[0m - %s\n' "scripts/features/registry.conf not found" >&2
	else
		while IFS='|' read -r fid fen fw fdesc; do
			[[ "${fid}" =~ ^[A-Za-z0-9_]+$ ]] || continue
			if [[ "${fen}" = "1" ]]; then
				enabled_count=$(( enabled_count + 1 ))
				if [[ ! -e "scripts/features/${fid}.sh" ]]; then
					format_table "feature ${fid}" "$(format_err "script missing")" && err_state="1"
					printf '\e[31mERROR\e[0m - %s\n' "registry enables ${fid} but scripts/features/${fid}.sh is missing" >&2
				else
					format_table "feature ${fid}" "$(format_noerr "Passed")"
				fi
			else
				format_table "feature ${fid}" "$(format_noerr "Disabled (retired)")"
			fi
		done < scripts/features/registry.conf
		if (( enabled_count == 0 )); then
			format_table "feature registry" "$(format_err "No enabled feature")" && err_state="1"
			printf '\e[31mERROR\e[0m - %s\n' "registry has no enabled feature - the scheduled runner would have nothing to pick" >&2
		else
			format_table "feature registry" "$(format_noerr "${enabled_count} enabled")"
		fi
	fi
	local wf
	for wf in runner.yml resharer.yml tagger.yml; do
		if [[ -e ".github/workflows/${wf}" ]]; then
			format_table "workflow ${wf}" "$(format_noerr "Passed")"
		else
			format_table "workflow ${wf}" "$(format_err "File not found")" && err_state="1"
			printf '\e[31mERROR\e[0m - %s\n' ".github/workflows/${wf} not found" >&2
		fi
	done
}

sub_check(){
	if [[ "${sub_posting}" = "1" ]]; then
		if [[ -z "${subtitle_file}" ]]; then
			format_table "subtitle_file" "$(format_err "Variable is empty")" && err_state="1"
			printf '\e[31mERROR\e[0m - %s\n' "Variable is empty" >&2
		elif [[ ! -e "${FRMENV_SUBS_FILE}" ]]; then
			format_table "subtitle_file" "$(format_err "File not found")" "subtitle_file" && err_state="1"
			printf '\e[31mERROR\e[0m - %s\n' "File not found" >&2
		elif [[ -z "$(<"${FRMENV_SUBS_FILE}")" ]]; then
			format_table "subtitle_file" "$(format_err "File is empty")" && err_state="1"
			printf '\e[31mERROR\e[0m - %s\n' "File is empty" >&2
		else
			format_table "subtitle_file" "$(format_noerr "Passed")"
		fi
	fi
}

frames_check(){
	frame_number="$(find frames/frame_* 2>/dev/null | wc -l)"
	if [[ ! -d frames ]]; then
		format_table "frames" "$(format_err "Frames directory not found")" && err_state="1"
		printf '\e[31mERROR\e[0m - %s\n' "Frames directory not found" >&2
	elif [[ "${frame_number}" -lt 1 ]]; then
		format_table "frames" "$(format_err "No frames available")" && err_state="1"
		printf '\e[31mERROR\e[0m - %s\n' "No frames available" >&2
	else
		format_table "frames" "$(format_noerr "Total Frames: ${frame_number}")"
	fi
	if ! [[ -e fb/frameiterator ]]; then
		format_table "frameiterator" "$(format_err "File not found")" && err_state="1"
		printf '\e[31mERROR\e[0m - %s\n' "File not found" >&2
	elif grep -vEq '^[0-9]*$' fb/frameiterator; then
		format_table "frameiterator" "$(format_err "Invalid format")" && err_state="1"
		printf '\e[31mERROR\e[0m - %s\n' "Invalid format" >&2
	else
		format_table "frameiterator" "$(format_noerr "Valid format")"
	fi
}

token_check(){
	check_name="$(curl -sLf "${FRMENV_API_ORIGIN}/me?fields=name&access_token=${1}" | jq -r .name)" || true
	if [[ -n "${page_name}" ]] && [[ "${check_name}" = "${page_name}" ]]; then
		format_table "fb_token" "$(format_noerr "Token is Working")"
	else
		format_table "fb_token" "$(format_err "An error occured")" && err_state="1"
		printf '\e[31mERROR\e[0m - %s\n' "An error occured" >&2
	fi
	if [[ "${gif_post}" = "1" ]]; then
		if curl -sLf -X HEAD "https://api.giphy.com/v1/gifs/trending?api_key=${2}" -o /dev/null; then
			format_table "gif_token" "$(format_noerr "Token is Working")"
		else
			format_table "gif_token" "$(format_err "An error occured")" && err_state="1"
			printf '\e[31mERROR\e[0m - %s\n' "An error occured" >&2
		fi
	fi
}

checkif season episode total_frame fph mins delay_action
sub_check
frames_check
features_check
token_check "${FRMENV_FBTOKEN}" "${FRMENV_GIFTOKEN}"
printf '\n</div>'
[[ "${err_state}" != "1" ]] || exit 1
: "success"