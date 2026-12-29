# shellcheck shell=bash
# Turns settings.conf into the game's own config files. Loaded by l4d2.sh.

# Settings the control page can load into a running game, without a restart.
write_live() {
	local mark="// Written by l4d2.sh"
	printf '%s\nl4d2_challenge_percent "%s"\nl4d2_challenge_manual "%s"\nl4d2_challenge_specials "%s"\n' "$mark" \
		"$EXTRA_PERCENT" "$MANUAL_PERCENT" "$SPECIALS_PERCENT" > "$GAME/cfg/sourcemod/l4d2_challenge.cfg"
	printf '%s\nl4d2_mapvote "%s"\n' "$mark" "$VOTE_MODE" > "$GAME/cfg/sourcemod/l4d2_mapvote.cfg"
	printf '%s\nl4d2_matchlog "%s"\n' "$mark" "$LOG_MODE" > "$GAME/cfg/sourcemod/l4d2_matchlog.cfg"
}

# The campaigns players can choose with !mapvote.
write_campaigns() {
	python3 -I "$HERE/l4d2kit/cli.py" campaigns "$INSTALL_DIR" "$SM/data/l4d2_campaigns.txt" \
		|| warn "Could not update the list for !mapvote"
}

write_settings() {
	say "Writing server configuration"
	local cfg="$GAME/cfg/server.cfg" mark="// Written by l4d2.sh"
	mkdir -p "$GAME/cfg/sourcemod" "$SM/configs"
	if [ -f "$cfg" ] && ! grep -qF "$mark" "$cfg"; then
		cp "$cfg" "$cfg.backup"
		echo "Saved your old server.cfg as server.cfg.backup"
	fi
	[ -s "$INSTALL_DIR/rcon-password" ] || make_secret "$INSTALL_DIR/rcon-password"
	touch "$cfg"; chmod 600 "$cfg"   # holds passwords
	cat > "$cfg" <<CFG
$mark. Change settings.conf instead, then run ./l4d2.sh settings
hostname "$SERVER_NAME"
// L4D2's own password window is broken, so the l4d2_password plugin checks the password instead
sv_password ""
z_difficulty "$DIFFICULTY"

// Player slots (sv_maxplayers comes from L4DToolZ)
sv_maxplayers $MAX_PLAYERS
sv_visiblemaxplayers $MAX_PLAYERS
sv_allow_lobby_connect_only 0

// Let friends keep their own skins and sound mods
sv_consistency 0

// Load all 8 survivor models in advance, which prevents crashes with 5+ players
sm_cvar precache_all_survivors 1

// Used by the web control page
rcon_password "$(cat "$INSTALL_DIR/rcon-password")"
sv_rcon_log 0

// Put your own extra commands in custom.cfg
exec custom.cfg
CFG
	[ -e "$GAME/cfg/custom.cfg" ] || echo "// Your own server commands. l4d2.sh never changes this file." > "$GAME/cfg/custom.cfg"

	# Settings not listed here use the plugin's defaults.
	cat > "$GAME/cfg/sourcemod/l4dmultislots.cfg" <<CFG
$mark
l4d_multislots_max_survivors "$MAX_PLAYERS"
l4d_multislots_min_survivors "4"
// Survivors 5+ start with a random basic (tier 1) weapon
l4d_multislots_firstweapon "18"
CFG

	printf '%s\nl4d2_clear_bodies "%s"\n' "$mark" "$BODY_MODE" > "$GAME/cfg/sourcemod/l4d2_clear_bodies.cfg"
	write_live
	write_campaigns

	local pw_cfg="$GAME/cfg/sourcemod/l4d2_password.cfg"
	local pw_text; pw_text="$(printf '%s\nl4d2_join_password "%s"' "$mark" "$SERVER_PASSWORD")"
	if [ -s "$pw_cfg" ] && [ "$(cat "$pw_cfg")" != "$pw_text" ]; then
		rm -f "$SM/data/l4d2_password_friends.txt"
		echo "The password changed, so everyone has to enter it once more."
	fi
	touch "$pw_cfg"; chmod 600 "$pw_cfg"
	printf '%s\n' "$pw_text" > "$pw_cfg"

	local admins="$SM/configs/admins_simple.ini" tag="; added by l4d2.sh"
	if [ -f "$admins" ]; then sed -i "/$tag\$/d" "$admins"; fi
	if [ -n "$ADMIN_STEAM_ID" ]; then
		printf '"%s" "99:z" %s\n' "$ADMIN_STEAM_ID" "$tag" >> "$admins"
	fi

	cat > "$INSTALL_DIR/start-l4d2.sh" <<RUN
#!/usr/bin/env bash
cd "$INSTALL_DIR" || exit 1
# While the game is off, the control page answers on this port. Wait until it has let go.
for _ in {1..80}; do [ -n "\$(ss -Hlun "sport = :$PORT")" ] || break; sleep 0.1; done
exec ./srcds_run -game left4dead2 -console -usercon -norestart -ip 0.0.0.0 -port $PORT +precache_all_survivors 1 +sv_gametypes $GAME_MODE +map $START_MAP $GAME_MODE
RUN
	chmod +x "$INSTALL_DIR/start-l4d2.sh"
}
