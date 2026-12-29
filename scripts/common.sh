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
get()  { curl -fsSL --retry 3 --create-dirs -o "$2" "$1" || die "Download failed: $1"; }

# Writes a random password to a file only you can read.
make_secret() { (umask 077; head -c 15 /dev/urandom | base64 | tr '+/' 'xy' > "$1"); }

need_installed() { [ -x "$INSTALL_DIR/srcds_run" ] || die "Not installed yet. Run: ./l4d2.sh install"; }
