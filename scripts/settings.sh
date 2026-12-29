# shellcheck shell=bash
# Reads and checks settings.conf. Loaded by l4d2.sh.

load_settings() {   # [file]
	local conf="${1:-$HERE/settings.conf}"
	[ -f "$conf" ] || die "There are no settings yet. Run: ./l4d2.sh setup"
	# shellcheck source=/dev/null
	. "$conf"
	# Defaults for settings.conf files from before these existed.
	DEAD_ZOMBIES="${DEAD_ZOMBIES:-fade}" WORKSHOP="${WORKSHOP:-}" SERVER_ADDRESS="${SERVER_ADDRESS:-}" WEB_PORT="${WEB_PORT:-8080}" INVITE_FOLDER="${INVITE_FOLDER:-}"
	ZOMBIE_MODE="${ZOMBIE_MODE:-auto}" ZOMBIE_PERCENT="${ZOMBIE_PERCENT:-100}" SPECIALS="${SPECIALS:-auto}" MAP_VOTE="${MAP_VOTE:-on}" MATCH_LOG="${MATCH_LOG:-on}"
	CHALLENGE="${CHALLENGE:-full}" AUTOSTART="${AUTOSTART:-no}" STOP_WHEN_EMPTY="${STOP_WHEN_EMPTY:-30}" WAKE_ON_JOIN="${WAKE_ON_JOIN:-on}"
	local v
	for v in "$SERVER_NAME" "$SERVER_PASSWORD"; do
		case "$v" in *[\"\;]*|*$'\n'*) die "Server name and password can't contain \" or ;" ;; esac
	done
	case "$SERVER_PASSWORD" in [+-]*) die "The password can't start with + or -" ;; esac
	[[ "$MAX_PLAYERS" =~ ^[1-9][0-9]?$ ]] && [ "$MAX_PLAYERS" -ge 4 ] && [ "$MAX_PLAYERS" -le 16 ] \
		|| die "MAX_PLAYERS must be from 4 to 16"
	[[ "$DIFFICULTY" =~ ^(Easy|Normal|Hard|Impossible)$ ]] \
		|| die "DIFFICULTY must be Easy, Normal, Hard or Impossible"
	[[ "$GAME_MODE" =~ ^(coop|realism)$ ]] || die "GAME_MODE must be coop or realism"
	[[ "$START_MAP" =~ ^[A-Za-z0-9_-]+$ ]] || die "START_MAP is not a valid map name"
	[[ "$PORT" =~ ^[1-9][0-9]{3,4}$ ]] && [ "$PORT" -ge 1024 ] && [ "$PORT" -le 65535 ] \
		|| die "PORT must be from 1024 to 65535"
	[[ "$WEB_PORT" =~ ^[1-9][0-9]{3,4}$ ]] && [ "$WEB_PORT" -ge 1024 ] && [ "$WEB_PORT" -le 65535 ] \
		&& [ "$WEB_PORT" != "$PORT" ] || die "WEB_PORT must be from 1024 to 65535 and different from PORT"
	[[ "$AUTOSTART" =~ ^(yes|no)$ ]] || die "AUTOSTART must be yes or no"
	[[ "$STOP_WHEN_EMPTY" =~ ^(0|[1-9][0-9]{0,3})$ ]] || die "STOP_WHEN_EMPTY must be a number of minutes, or 0"
	[[ "$WAKE_ON_JOIN" =~ ^(on|off)$ ]] || die "WAKE_ON_JOIN must be on or off"
	[[ -z "$ADMIN_STEAM_ID" || "$ADMIN_STEAM_ID" =~ ^STEAM_[01]:[01]:[0-9]+$ ]] \
		|| die "ADMIN_STEAM_ID should look like STEAM_1:0:12345678"
	case "$DEAD_ZOMBIES" in
		normal) BODY_MODE=0 ;; fade) BODY_MODE=1 ;; vanish) BODY_MODE=2 ;;
		*) die "DEAD_ZOMBIES must be fade, vanish or normal" ;;
	esac
	case "$CHALLENGE" in
		off) EXTRA_PERCENT=0 ;; light) EXTRA_PERCENT=12.5 ;; full) EXTRA_PERCENT=25 ;;
		*) die "CHALLENGE must be full, light or off" ;;
	esac
	[[ "$ZOMBIE_PERCENT" =~ ^[1-9][0-9]{1,2}$ ]] && [ "$ZOMBIE_PERCENT" -ge 50 ] && [ "$ZOMBIE_PERCENT" -le 250 ] \
		|| die "ZOMBIE_PERCENT must be from 50 to 250"
	case "$ZOMBIE_MODE" in
		auto) MANUAL_PERCENT=0 ;; manual) MANUAL_PERCENT="$ZOMBIE_PERCENT" ;;
		*) die "ZOMBIE_MODE must be auto or manual" ;;
	esac
	case "$SPECIALS" in
		auto) SPECIALS_PERCENT=0 ;; 100|150|200|300) SPECIALS_PERCENT="$SPECIALS" ;;
		*) die "SPECIALS must be auto, 100, 150, 200 or 300" ;;
	esac
	case "$MAP_VOTE" in on) VOTE_MODE=1 ;; off) VOTE_MODE=0 ;; *) die "MAP_VOTE must be on or off" ;; esac
	case "$MATCH_LOG" in on) LOG_MODE=1 ;; off) LOG_MODE=0 ;; *) die "MATCH_LOG must be on or off" ;; esac
	local links; read -ra links <<<"${WORKSHOP//$'\n'/ }"
	for v in "${links[@]}"; do
		[[ "$v" =~ ^[0-9]+$ || "$v" =~ [?\&]id=[0-9]+ ]] \
			|| die "WORKSHOP should be Workshop links or ID numbers, with spaces between them"
	done
	[[ "$SERVER_ADDRESS" =~ ^[A-Za-z0-9.-]*$ ]] || die "SERVER_ADDRESS should be an IP or a name, without the port"
	[[ "$INSTALL_DIR" =~ ^/[A-Za-z0-9_./-]+$ ]] || die "INSTALL_DIR must be a full path without spaces"
	[[ -z "$INVITE_FOLDER" || "$INVITE_FOLDER" =~ ^/[A-Za-z0-9_./-]+$ ]] || die "INVITE_FOLDER must be a full path without spaces"
	GAME="$INSTALL_DIR/left4dead2"
	SM="$GAME/addons/sourcemod"
}

# ask <question> <default>: prints the answer.
ask() {
	local answer
	read -rp "$1${2:+ [$2]}: " answer || die "No answer given"
	printf '%s' "${answer:-$2}"
}

# Creates settings.conf from a few questions.
setup() {
	local conf="$HERE/settings.conf" name password slots address
	if [ -f "$conf" ]; then
		echo "You already have settings.conf. Edit that file, or use the web control page."
		return 0
	fi
	echo "A few questions. Press Enter to accept the answer in [brackets]."
	echo "You can change everything later."
	echo
	name="$(ask "Server name" "Left 4 Dead 2 with friends")"
	password="$(ask "Password for friends" "$(LC_ALL=C tr -dc 'a-hjkmnp-z2-9' < <(head -c 400 /dev/urandom) | cut -c1-8)")"
	slots="$(ask "Most players at once, 4 to 16" "8")"
	address="$(ask "Your public IP or domain name, for the invite page (can be empty)" "")"
	case "$name$password$slots$address" in *[\"\$\`\\\;]*) die "Please don't use \" \$ \` \\ or ; in the answers. Run setup again." ;; esac
	(umask 077; cp "$HERE/settings.example.conf" "$conf.new")
	set_value() { awk -v k="$1" -v v="$2" 'index($0, k "=") == 1 { print k "=" v; next } { print }' "$conf.new" > "$conf.tmp"; cat "$conf.tmp" > "$conf.new"; rm -f "$conf.tmp"; }
	(umask 077; : > "$conf.tmp")
	set_value SERVER_NAME "\"$name\""; set_value SERVER_PASSWORD "\"$password\""
	set_value MAX_PLAYERS "$slots"; set_value SERVER_ADDRESS "\"$address\""
	# Check the answers before keeping them.
	if ! (load_settings "$conf.new"); then rm -f "$conf.new"; die "Nothing was saved. Run setup again."; fi
	mv "$conf.new" "$conf"
	echo
	echo "Saved to settings.conf. Next, run:  ./l4d2.sh install"
}
