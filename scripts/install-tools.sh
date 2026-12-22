#!/usr/bin/env bash
# Install the Linux x86_64 builds of the tools rokit.toml pins into $1 (default ~/.local/bin).
# CI uses this; on Windows run `rokit install` instead. Downloads release assets directly,
# so it needs no GitHub API token.
set -euo pipefail

dest="${1:-$HOME/.local/bin}"
mkdir -p "$dest"
dest="$(cd "$dest" && pwd)"
cd "$(dirname "$0")/.."

# `tool owner repo version` for each pin in rokit.toml's [tools] table (`name = "owner/repo@version"`, either
# quote). Other tables are skipped; any other line in [tools] is an error, so no tool goes missing silently.
rokit_pins() {
	local line table="" header pin blank
	header='^[[:space:]]*(\[+[^]]*\]+)'
	pin="^[[:space:]]*([A-Za-z0-9_-]+)[[:space:]]*=[[:space:]]*([\"'])([A-Za-z0-9_.-]+)/([A-Za-z0-9_.-]+)@([A-Za-z0-9_.+-]+)([\"'])[[:space:]]*(#.*)?$"
	blank='^[[:space:]]*(#.*)?$'
	while IFS= read -r line || [ -n "$line" ]; do
		line="${line%$'\r'}"
		if [[ $line =~ $header ]]; then
			table="${BASH_REMATCH[1]//[[:space:]]/}"
		elif [ "$table" != "[tools]" ] || [[ $line =~ $blank ]]; then
			continue
		elif [[ $line =~ $pin ]] && [ "${BASH_REMATCH[2]}" = "${BASH_REMATCH[6]}" ]; then
			echo "${BASH_REMATCH[1]} ${BASH_REMATCH[3]} ${BASH_REMATCH[4]} ${BASH_REMATCH[5]}"
		else
			echo "unreadable [tools] line in $1: $line" >&2
			return 1
		fi
	done <"$1"
}

pins="$(rokit_pins rokit.toml)"
[ -n "$pins" ] || { echo "no [tools] pins in rokit.toml" >&2; exit 1; }

echo "$pins" |
	while read -r tool owner name version; do
		tmp="$(mktemp -d)"
		got=""
		for tag in "v$version" "$version"; do
			for asset in "$tool-$version-linux-x86_64.zip" "$tool-$version-linux.zip" "$tool-linux-x86_64.zip"; do
				if curl -fsSL --retry 3 -o "$tmp/tool.zip" "https://github.com/$owner/$name/releases/download/$tag/$asset" 2>/dev/null; then
					got=1
					break 2
				fi
			done
		done
		[ -n "$got" ] || { echo "no Linux release asset found for $tool $version" >&2; exit 1; }
		unzip -q -o "$tmp/tool.zip" -d "$tmp/x"
		install -m 755 "$(find "$tmp/x" -type f -name "$tool" | head -1)" "$dest/$tool"
		rm -rf "$tmp"
		echo "installed $tool $version"
	done
