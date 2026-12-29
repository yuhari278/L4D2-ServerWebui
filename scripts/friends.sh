# shellcheck shell=bash
# Custom maps and the page you send to friends. Loaded by l4d2.sh.

sync_maps() {
	say "Downloading Workshop maps"
	command -v python3 >/dev/null || sudo apt-get install -y python3
	python3 -I "$HERE/l4d2kit/cli.py" sync "$WORKSHOP" "$GAME/addons" "$INSTALL_DIR/workshop-maps.json"
}

make_invite() {
	[ -n "$SERVER_ADDRESS" ] || die "Set SERVER_ADDRESS in settings.conf first"
	python3 -I "$HERE/l4d2kit/cli.py" invite "$SERVER_NAME" "$SERVER_ADDRESS" "$PORT" "$SERVER_PASSWORD" "$WORKSHOP" "$HERE/invite.html"
	echo "Wrote $HERE/invite.html. Send it only to friends: it contains the server password."
	# The web server shows only this one file, at a secret link. See docs/invite-link.md.
	if [ -n "$INVITE_FOLDER" ] && [ -d "$INVITE_FOLDER" ]; then
		if install -m 644 "$HERE/invite.html" "$INVITE_FOLDER/.new" && mv "$INVITE_FOLDER/.new" "$INVITE_FOLDER/index.html"; then
			echo "The page at your invite link is updated too."
		else
			warn "Could not update the page at your invite link"
		fi
	fi
}

# Keep the invite link up to date after the password, name or maps change.
refresh_page() {
	if [ -n "$SERVER_ADDRESS" ] && [ -n "$INVITE_FOLDER" ] && [ -d "$INVITE_FOLDER" ]; then make_invite; fi
}
