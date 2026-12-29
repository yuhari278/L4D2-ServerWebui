# shellcheck shell=bash
# Messages, downloads and cleaning up. Loaded by l4d2.sh.

TMP="" KEEPALIVE=""
cleanup() {
	[ -z "$KEEPALIVE" ] || kill "$KEEPALIVE" 2>/dev/null || true
	[ -z "$TMP" ] || rm -rf -- "$TMP"
}
trap cleanup EXIT

say()  { printf '\n==> %s\n' "$*"; }
warn() { printf 'WARNING: %s\n' "$*" >&2; }
die()  { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
# get <url> <file>: gives up on a connection that stalls, and never leaves half a file behind.
get() {
	curl -fsSL --retry 2 --connect-timeout 15 --speed-limit 1000 --speed-time 15 --create-dirs -o "$2.part" "$1" \
		|| die "Download failed: $1"
	mv "$2.part" "$2"
}

# get_exact <url> <file> <sha256>: stops if the file isn't the one this kit was tested with.
get_exact() {
	get "$1" "$2"
	echo "$3  $2" | sha256sum -c --quiet - || die "This download is damaged or was changed: $1"
}

# Only one command at a time may change the game's files. The control page won't start the game meanwhile.
hold_lock() {
	mkdir -p "$INSTALL_DIR"
	exec 9>"$INSTALL_DIR/.busy"
	flock -w 30 9 || die "Another ./l4d2.sh command is still working. Try again when it's done."
}

# Writes a random password to a file only you can read.
make_secret() { (umask 077; head -c 15 /dev/urandom | base64 | tr '+/' 'xy' > "$1"); }

need_installed() { [ -x "$INSTALL_DIR/srcds_run" ] || die "Not installed yet. Run: ./l4d2.sh install"; }
