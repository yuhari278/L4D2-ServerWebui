#!/usr/bin/env bash
# Downloads every plugin and builds it, in a temporary folder and without the game. Takes about a minute.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
dir="$(mktemp -d)"
trap 'rm -rf -- "$dir"' EXIT
mkdir -p "$dir/game/left4dead2/cfg"
printf '#!/bin/sh\n' > "$dir/game/srcds_run"; chmod +x "$dir/game/srcds_run"
cp -r "$here"/{l4d2.sh,scripts,l4d2kit,plugins} "$dir/"
sed "s|^INSTALL_DIR=.*|INSTALL_DIR=\"$dir/game\"|" "$here/settings.example.conf" > "$dir/settings.conf"

"$dir/l4d2.sh" plugins
sm="$dir/game/left4dead2/addons/sourcemod"
for source in "$here"/plugins/*.sp; do
	[ -s "$sm/plugins/$(basename "$source" .sp).smx" ] || { echo "MISSING $source"; exit 1; }
done
# Every plugin that ./l4d2.sh check looks for must have been installed.
for name in $(sed -n '/^\tfor f in left4dhooks/,/; do/p' "$here/scripts/services.sh" | grep -oE 'l(eft)?4d[a-zA-Z0-9_]*'); do
	[ -s "$sm/plugins/$name.smx" ] || { echo "MISSING $name"; exit 1; }
done

echo "Trying a backup and going back to it"
echo old > "$sm/gamedata/marker.txt"; echo friend > "$sm/data/l4d2_password_friends.txt"
"$dir/l4d2.sh" plugins > /dev/null
echo new > "$sm/gamedata/marker.txt"; echo "friend 2" >> "$sm/data/l4d2_password_friends.txt"; touch "$dir/game/left4dead2/addons/map.vpk"
rm "$sm/plugins/l4d2_mapvote.smx"
if "$dir/l4d2.sh" restore < /dev/null > "$dir/asked"; then echo "It should have asked first"; exit 1; fi
grep -q "come back: *l4d2_mapvote" "$dir/asked" || { echo "It did not say what changes"; cat "$dir/asked"; exit 1; }
[ "$(cat "$sm/gamedata/marker.txt")" = new ] || { echo "It changed something without asking"; exit 1; }
"$dir/l4d2.sh" restore --yes
[ "$(cat "$sm/gamedata/marker.txt")" = old ] || { echo "The old files did not come back"; exit 1; }
[ "$(wc -l < "$sm/data/l4d2_password_friends.txt")" = 2 ] || { echo "A new friend was forgotten"; exit 1; }
[ -e "$dir/game/left4dead2/addons/map.vpk" ] || { echo "A map was lost"; exit 1; }
"$dir/l4d2.sh" restore --yes > "$dir/asked"
grep -q "LOSE: *l4d2_mapvote" "$dir/asked" || { echo "It did not warn about a plugin that goes away"; exit 1; }
[ "$(cat "$sm/gamedata/marker.txt")" = new ] || { echo "Going back could not be undone"; exit 1; }
[ "$(find "$dir/game/backups" -name '*.tar.gz' | wc -l)" -le 3 ] || { echo "Too many backups"; exit 1; }
[ -z "$(find "$dir/game/backups" -name '*.tar.gz' -perm /077)" ] || { echo "Others can read the backups"; exit 1; }

echo "Trying an update without internet"
before="$(find "$dir/game/left4dead2" -type f -exec sha256sum {} + | sort | sha256sum)"
mkdir "$dir/offline"; printf '#!/bin/sh\nexit 6\n' > "$dir/offline/curl"; chmod +x "$dir/offline/curl"
if PATH="$dir/offline:$PATH" "$dir/l4d2.sh" plugins > /dev/null 2>&1; then echo "It should have stopped"; exit 1; fi
[ "$before" = "$(find "$dir/game/left4dead2" -type f -exec sha256sum {} + | sort | sha256sum)" ] || { echo "It changed the plugins"; exit 1; }
echo "All plugins work"
