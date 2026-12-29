# shellcheck shell=bash
# Installs the game, SourceMod and the plugins. Loaded by l4d2.sh.

# Plugin versions. These are pinned so an upstream change can't break the server.
SM_BRANCH="1.12"
L4DTOOLZ_URL="https://github.com/fdxx/l4dtoolz/releases/download/v0.5.2/l4dtoolz-linux-8d3b155.zip"
L4DTOOLZ_SHA256="c19a2e098dc792e616435196cc1a8b8540903446d85ff6ac6ad832507fc3464c"
DHOOKS_RAW="https://raw.githubusercontent.com/SilvDev/Left4DHooks/42fdd4681fc682b51fc91d2cc85e4313c6bdbf0e/sourcemod"
SLOTS_RAW="https://raw.githubusercontent.com/fbef0102/L4D1_2-Plugins/9daf6b7ef93d7d2b146e3f06ad40f53dff60333c"

install_packages() {
	say "Installing system packages"
	command -v apt-get >/dev/null || die "This script supports Debian and Ubuntu only"
	[ "$(dpkg --print-architecture)" = amd64 ] || die "A 64-bit Intel/AMD machine is required (not ARM)"
	sudo dpkg --add-architecture i386
	sudo apt-get update
	# Newer Debian/Ubuntu releases renamed this package.
	local curl32="libcurl4:i386"
	if [ -n "$(apt-cache show libcurl4t64:i386 2>/dev/null)" ]; then curl32="libcurl4t64:i386"; fi
	sudo apt-get install -y ca-certificates curl tar unzip iproute2 python3 \
		lib32gcc-s1 lib32stdc++6 lib32z1 libsdl2-2.0-0:i386 "$curl32"
}

install_game() {
	say "Installing or updating the L4D2 server (large download)"
	mkdir -p "$STEAMCMD_DIR" "$INSTALL_DIR"
	if [ ! -x "$STEAMCMD_DIR/steamcmd.sh" ]; then
		get https://steamcdn-a.akamaihd.net/client/installer/steamcmd_linux.tar.gz "$TMP/steamcmd.tar.gz"
		tar -xzf "$TMP/steamcmd.tar.gz" -C "$STEAMCMD_DIR"
	fi
	"$STEAMCMD_DIR/steamcmd.sh" +quit || true   # lets SteamCMD update itself

	local args=(+force_install_dir "$INSTALL_DIR" +login anonymous)
	if [ ! -f "$INSTALL_DIR/srcds_linux" ]; then
		# A plain first install fails with "Invalid platform":
		# https://github.com/ValveSoftware/steam-for-linux/issues/11522
		args+=(+@sSteamCmdForcePlatformType windows +app_update "$APP_ID")
	fi
	args+=(+@sSteamCmdForcePlatformType linux +app_update "$APP_ID" validate +quit)

	local try ok=0
	for try in 1 2 3; do
		if "$STEAMCMD_DIR/steamcmd.sh" "${args[@]}" && [ -f "$INSTALL_DIR/srcds_linux" ]; then ok=1; break; fi
		warn "SteamCMD attempt $try of 3 did not finish"
		sleep 5
	done
	[ "$ok" = 1 ] || die "The game server did not install. Check disk space, then run this again."

	mkdir -p "$HOME/.steam/sdk32"
	[ -e "$HOME/.steam/sdk32/steamclient.so" ] \
		|| ln -sfn "$STEAMCMD_DIR/linux32/steamclient.so" "$HOME/.steam/sdk32/steamclient.so"
}

# build_plugin <source file> [extra compiler options]
build_plugin() {
	local name; name="$(basename "$1" .sp)"
	mkdir -p "$TMP/build"
	"$SM/scripting/spcomp" "$1" -i"$SM/scripting/include" "${@:2}" \
		-o"$TMP/build/$name.smx" > "$TMP/build/$name.log" 2>&1 \
		|| { cat "$TMP/build/$name.log" >&2; die "Could not build $name"; }
	install -m 644 "$TMP/build/$name.smx" "$SM/plugins/$name.smx"
	echo "Built $name"
}

# The plugins that come with this kit, in the plugins folder.
build_own_plugins() {
	local f
	for f in "$HERE"/plugins/*.sp; do build_plugin "$f"; done
}

install_mods() {
	say "Installing Metamod and SourceMod $SM_BRANCH"
	local mm sm keep=()
	mm="$(curl -fsSL "https://mms.alliedmods.net/mmsdrop/$SM_BRANCH/mmsource-latest-linux")" || die "Can't reach the Metamod site"
	sm="$(curl -fsSL "https://sm.alliedmods.net/smdrop/$SM_BRANCH/sourcemod-latest-linux")" || die "Can't reach the SourceMod site"
	get "https://mms.alliedmods.net/mmsdrop/$SM_BRANCH/$mm" "$TMP/mm.tar.gz"
	get "https://sm.alliedmods.net/smdrop/$SM_BRANCH/$sm" "$TMP/sm.tar.gz"
	# On later runs keep your own SourceMod configuration.
	if [ -d "$SM/configs" ]; then keep=(--exclude='addons/sourcemod/configs' --exclude='cfg'); fi
	tar -xzf "$TMP/mm.tar.gz" -C "$GAME"
	tar -xzf "$TMP/sm.tar.gz" -C "$GAME" "${keep[@]}"

	say "Installing L4DToolZ (player limit)"
	get "$L4DTOOLZ_URL" "$TMP/l4dtoolz.zip"
	echo "$L4DTOOLZ_SHA256  $TMP/l4dtoolz.zip" | sha256sum -c --quiet - || die "The L4DToolZ download is damaged or was changed"
	unzip -q "$TMP/l4dtoolz.zip" -d "$TMP/l4dtoolz"
	local vdf
	vdf="$(find "$TMP/l4dtoolz" -name l4dtoolz.vdf -print -quit)"
	[ -n "$vdf" ] || die "The L4DToolZ download has an unexpected layout"
	cp -r "$(dirname "$vdf")/." "$GAME/addons/"

	say "Installing Left 4 DHooks and the extra survivors plugin"
	local f inc="$TMP/build/include" p
	get "$DHOOKS_RAW/plugins/left4dhooks.smx"          "$SM/plugins/left4dhooks.smx"
	get "$DHOOKS_RAW/gamedata/left4dhooks.l4d2.txt"    "$SM/gamedata/left4dhooks.l4d2.txt"
	get "$DHOOKS_RAW/data/left4dhooks.l4d2.cfg"        "$SM/data/left4dhooks.l4d2.cfg"
	for f in left4dhooks left4dhooks_anim left4dhooks_lux_library left4dhooks_silver left4dhooks_stocks; do
		get "$DHOOKS_RAW/scripting/include/$f.inc" "$inc/$f.inc"
	done
	for f in multicolors multicolors/colors multicolors/morecolors l4d_CreateSurvivorBot; do
		get "$SLOTS_RAW/scripting_1.12/include/$f.inc" "$inc/$f.inc"
	done
	get "$SLOTS_RAW/l4d_CreateSurvivorBot/gamedata/l4d_CreateSurvivorBot.txt" "$SM/gamedata/l4d_CreateSurvivorBot.txt"
	get "$SLOTS_RAW/l4dmultislots/translations/l4dmultislots.phrases.txt" "$SM/translations/l4dmultislots.phrases.txt"
	# These are source code only, so build them here.
	chmod +x "$SM/scripting/spcomp"
	for p in l4d_CreateSurvivorBot l4dmultislots; do
		get "$SLOTS_RAW/$p/scripting/$p.sp" "$TMP/build/$p.sp"
		build_plugin "$TMP/build/$p.sp" -i"$inc"
	done
	build_own_plugins
}
