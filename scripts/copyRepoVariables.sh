#!/usr/bin/env bash

SCRIPT_DIR=$(dirname $(readlink -fn $0))
OVERWRITE=false
FORCE=false
VERBOSE=false
. ${SCRIPT_DIR}/ci.functions

for v in SRC_REPO DST_REPO ; do
	assert_env_variable $v || exit 1
done

set -e -E -o pipefail

#gh api --slurp --paginate "/repos/${SRC_REPO}/actions/variables" | jq '.' >/tmp/srcin.json
jq 'map(.variables[]) | sort_by(.name)' /tmp/srcin.json > /tmp/srcvars.json
count=$(jq 'length' /tmp/srcvars.json)
debug_out "${count} variables read from ${SRC_REPO}"

gh api --slurp --paginate "/repos/${DST_REPO}/actions/variables" | jq . >/tmp/dstin.json
jq 'map(.variables[]) | sort_by(.name) | map({ key: .name, value }) | from_entries' /tmp/dstin.json >/tmp/dstvars.json
dst_count=$(jq 'length' /tmp/dstvars.json)
debug_out "${dst_count} existing variables read from ${DST_REPO}"

[ -f /tmp/gh-vars.env ] && rm /tmp/gh-vars.env || :

declare -i set_count=0
for (( ix=0 ; ix < count ; ix++ )) ; do
	read -r blob < <(jq -c --argjson ix "${ix}" '.[$ix] | { name, value }' /tmp/srcvars.json)
	read -r name < <(jq -r '.name' <<<"${blob}")
	read -r value < <(jq -c -r '.value | tojson' <<<"${blob}")

	read -r dst_value < <(jq -r --arg key "${name}" '.[$key] // "" | tojson' /tmp/dstvars.json)
	if [ "${dst_value}" != '""' ] ; then
		if ${OVERWRITE} ; then
			if ${FORCE} || [[ "${dst_value}" != "${value}" ]] ; then
				verbose_out "Updating variable ${name}"
				echo "${name}=${value}" >> /tmp/gh-vars.env
				set_count+=1
			else
				verbose_out "Variable ${name} already exists and is the same.  Skipping."
			fi
		else
			verbose_out "Variable ${name} already exists.  Not overwriting."
		fi
	else
		verbose_out "Adding variable ${name}"
		echo "${name}=${value}" >> /tmp/gh-vars.env
		set_count+=1
	fi
	
done

if [ -f /tmp/gh-vars.env ] && [ ${set_count} -gt 0 ] ; then
	debug_out "Setting ${set_count} variables in ${DST_REPO}"
	gh variable set -R "${DST_REPO}" -f /tmp/gh-vars.env
else
	debug_out "No variables to set in ${DST_REPO}"
fi

exit 0
