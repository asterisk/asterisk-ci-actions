#!/usr/bin/env bash

SCRIPT_DIR=$(dirname $(readlink -fn $0))
. ${SCRIPT_DIR}/ci.functions

for v in SRC_REPO DST_REPO OVERWRITE ; do
	assert_env_variable $v || exit 1
done

gh api --paginate "/repos/${SRC_REPO}/actions/variables" | jq . >/tmp/srcin.json
jq -s 'map(.variables[]) | map({ key: .name, value: .}) | from_entries' /tmp/srcin.json >/tmp/srcvars.json
declare -A SRC_VARS
while IFS='=' read -r key value; do
	# Skip empty lines or comments
	[[ -z "$key" || "$key" == \#* ]] && continue
	SRC_VARS["$key"]="$value"
done < <(jq -r 'map(.name + "=" + (.value))[]' /tmp/srcvars.json)
mapfile -t SRC_VARS_SORTED < <(jq -r 'map(.name) | sort[]' /tmp/srcvars.json)

gh api --paginate "/repos/${DST_REPO}/actions/variables" | jq . >/tmp/dstin.json
jq -s 'map(.variables[]) | sort_by(.name)' /tmp/dstin.json >/tmp/dstvars.json
declare -A DST_VARS
while IFS='=' read -r key value; do
	# Skip empty lines or comments
	[[ -z "$key" || "$key" == \#* ]] && continue
	DST_VARS["$key"]="$value"
done < <(jq -r 'map(.name + "=" + (.value))[]' /tmp/dstvars.json)

for var in "${SRC_VARS_SORTED[@]}" ; do
	read -r blob <<-EOF
	{
		"name": "${var}",
		"value": "${SRC_VARS[$var]}"
	}
	EOF
	if [[ -n "${DST_VARS[$var]}" ]] ; then
		if ${OVERWRITE} ; then
			if [[ "${DST_VARS[$var]}" != "${SRC_VARS[$var]}" ]] ; then
				echo "Updating variable ${var}"
				gh api --method PATCH "/repos/${DST_REPO}/actions/variables/${var}" --input - <<< "${blob}" || :
			else
				echo "Variable ${var} already exists and is the same.  Skipping."
			fi
		else
			echo "Variable ${var} already exists.  Not overwriting."
		fi
	else
		echo "Adding variable ${var}"
		gh api --method POST "/repos/${DST_REPO}/actions/variables" --input - <<< "${blob}" || :
	fi
done

exit 0
