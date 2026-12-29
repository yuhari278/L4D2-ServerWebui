# shellcheck shell=bash
# Saves the plugins and settings before a change, and puts them back. Loaded by l4d2.sh.

KEEP_BACKUPS=3

# Everything except the game itself and the maps, which can be downloaded again.
save_backup() {
	local folder="$INSTALL_DIR/backups" file f mine=() own=()
	[ -d "$SM" ] || return 0
	say "Saving a copy of the plugins and settings"
	(umask 077; mkdir -p "$folder")
	file="$folder/$(date +%Y-%m-%d-%H%M%S).tar.gz"
	for f in rcon-password web-password workshop-maps.json; do if [ -f "$INSTALL_DIR/$f" ]; then own+=("$f"); fi; done
	for f in settings.conf invite-link.txt; do if [ -f "$HERE/$f" ]; then mine+=("$f"); fi; done
	(umask 077; tar -czf "$file.part" --exclude='*.vpk' -C "$GAME" addons cfg \
		-C "$INSTALL_DIR" "${own[@]}" -C "$HERE" "${mine[@]}") || die "Could not save a copy, so nothing was changed"
	mv "$file.part" "$file"
	echo "Saved $file"
	# Names start with the date, so the oldest come first.
	local all=("$folder"/[0-9]*.tar.gz)
	while [ "${#all[@]}" -gt "$KEEP_BACKUPS" ]; do rm -f -- "${all[0]}"; all=("${all[@]:1}"); done
}

# Says which plugins a saved copy would remove, bring back or replace.
describe_restore() {   # <plugins folder in the copy> <file>
	local f name back="" gone="" other=""
	for f in "$1"/*.smx; do
		name="$(basename "$f" .smx)"
		if [ ! -e "$SM/plugins/$name.smx" ]; then back+=" $name"
		elif ! cmp -s "$f" "$SM/plugins/$name.smx"; then other+=" $name"; fi
	done
	for f in "$SM"/plugins/*.smx; do
		name="$(basename "$f" .smx)"
		[ -e "$1/$name.smx" ] || gone+=" $name"
	done
	name="$(basename "$2" .tar.gz)"
	say "The copy saved on ${name:0:10} at ${name:11:2}:${name:13:2}"
	if [ -n "$gone" ]; then echo "Plugins you will LOSE:   $gone"; fi
	if [ -n "$back" ]; then echo "Plugins that come back:  $back"; fi
	if [ -n "$other" ]; then echo "Replaced by its own copy:$other"; fi
	if [ -z "$gone$back" ]; then echo "You keep the same set of plugins."; fi
	echo "The plugins' settings go back too."
}

# Puts the plugins and their settings back. settings.conf, the maps and the game stay as they are.
restore_backup() {   # [--yes] [file]
	local all=("$INSTALL_DIR"/backups/[0-9]*.tar.gz) file new d keep sure=no
	if [ "${1:-}" = --yes ]; then sure=yes; shift; fi
	file="${1:-${all[-1]}}"
	[ -f "$file" ] || die "There is no saved copy yet. One is made before each update."
	new="$(mktemp -d "$INSTALL_DIR/.restore.XXXXXX")"
	if ! tar -xzf "$file" -C "$new" || [ ! -d "$new/addons/sourcemod" ] || [ ! -d "$new/cfg" ]; then
		rm -rf -- "$new"; die "This copy can't be used: $file"
	fi
	describe_restore "$new/addons/sourcemod/plugins" "$file"
	if [ "$sure" = no ]; then
		local answer=""
		[ ! -t 0 ] || read -rp "Put this copy back? Type yes to continue: " answer || true
		if [ "$answer" != yes ]; then rm -rf -- "$new"; echo "Nothing was changed."; return 1; fi
	fi
	save_backup   # so this can be undone too
	local was_on=0
	if systemctl is-active --quiet "$SERVICE" 2>/dev/null; then was_on=1; sudo systemctl stop "$SERVICE"; fi
	say "Putting back $file"
	# What players did since then is not part of an update, so keep it.
	for keep in l4d2_password_friends.txt l4d2_matches; do
		if [ -e "$SM/data/$keep" ]; then rm -rf -- "$new/addons/sourcemod/data/$keep"; cp -a "$SM/data/$keep" "$new/addons/sourcemod/data/"; fi
	done
	for d in metamod sourcemod l4dtoolz; do
		if [ -d "$new/addons/$d" ]; then rm -rf -- "${GAME:?}/addons/$d"; mv "$new/addons/$d" "$GAME/addons/$d"; fi
	done
	find "$new/addons" -maxdepth 1 -type f -exec cp -p -t "$GAME/addons" {} +
	cp -a "$new/cfg/." "$GAME/cfg/"
	rm -rf -- "$new"
	if [ "$was_on" = 1 ]; then sudo systemctl start "$SERVICE"; echo "Server started."; fi
	echo "Done. To undo this, run ./l4d2.sh restore again."
}
