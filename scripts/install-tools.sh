#!/usr/bin/env bash
# Install the Linux x86_64 builds of the tools rokit.toml pins into $1 (default ~/.local/bin).
# CI uses this; on Windows run `rokit install` instead. Downloads release assets directly,
# so it needs no GitHub API token.
set -euo pipefail

dest="${1:-$HOME/.local/bin}"
mkdir -p "$dest"
dest="$(cd "$dest" && pwd)"
cd "$(dirname "$0")/.."

sed -nE 's/^[[:space:]]*([A-Za-z0-9_-]+)[[:space:]]*=[[:space:]]*"([^/"]+)\/([^@"]+)@([^"]+)".*/\1 \2 \3 \4/p' rokit.toml |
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
