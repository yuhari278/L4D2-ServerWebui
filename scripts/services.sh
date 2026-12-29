# shellcheck shell=bash
# Running in the background, the control page and the health check. Loaded by l4d2.sh.

# Match "start when the machine starts" to the AUTOSTART setting.
apply_autostart() {
	local now=no
	if systemctl is-enabled --quiet "$SERVICE" 2>/dev/null; then now=yes; fi
	[ "$now" != "$AUTOSTART" ] || return 0
	if [ "$AUTOSTART" = yes ]; then sudo systemctl enable "$SERVICE"; else sudo systemctl disable "$SERVICE"; fi
}

# New settings and maps load at the next start, so a server that is off stays off.
restart_if_running() {
	if systemctl is-active --quiet "$SERVICE"; then
		sudo systemctl restart "$SERVICE"
		echo "Server restarted."
	else
		echo "The server is off. This takes effect when you start it."
	fi
}

install_service() {
	say "Setting up the game service"
	sudo tee "/etc/systemd/system/$SERVICE.service" >/dev/null <<UNIT
[Unit]
Description=Left 4 Dead 2 server
Wants=network-online.target
After=network-online.target

[Service]
User=$(id -un)
WorkingDirectory=$INSTALL_DIR
ExecStart=$INSTALL_DIR/start-l4d2.sh
Restart=always
RestartSec=10

[Install]
WantedBy=multi-user.target
UNIT
	sudo systemctl daemon-reload
	apply_autostart
}

install_web() {
	[ -s "$INSTALL_DIR/rcon-password" ] || die "Run ./l4d2.sh settings first"
	[ -s "$INSTALL_DIR/web-password" ] || make_secret "$INSTALL_DIR/web-password"
	say "Setting up the web control page"
	# Let the page start, stop and restart the game server, and nothing else, without a password.
	local a rule=""
	for a in start stop restart; do
		rule+="${rule:+, }/usr/bin/systemctl $a $SERVICE, /bin/systemctl $a $SERVICE"
	done
	echo "$(id -un) ALL=(root) NOPASSWD: $rule" > "$TMP/sudoers"
	sudo visudo -cqf "$TMP/sudoers" || die "Could not create a valid sudo rule"
	sudo install -m 440 -o root -g root "$TMP/sudoers" /etc/sudoers.d/l4d2-web
	sudo tee /etc/systemd/system/l4d2-web.service >/dev/null <<UNIT
[Unit]
Description=Left 4 Dead 2 web control page
After=network-online.target
Wants=network-online.target

[Service]
User=$(id -un)
SupplementaryGroups=systemd-journal
ExecStart=/usr/bin/python3 -I "$HERE/webui.py" "$INSTALL_DIR" $WEB_PORT
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
UNIT
	sudo systemctl daemon-reload
	sudo systemctl enable l4d2-web
	sudo systemctl restart l4d2-web
	sleep 2
	systemctl is-active --quiet l4d2-web || die "The page did not start. See: sudo journalctl -u l4d2-web"
	local ip
	ip="$(hostname -I | awk '{print $1}')"
	echo "Open:      http://${ip:-<server address>}:$WEB_PORT"
	echo "Password:  $(cat "$INSTALL_DIR/web-password")"
	echo "It works from your home network only. Do not forward port $WEB_PORT on your router."
}

remove_web() {
	sudo systemctl disable --now l4d2-web || true
	sudo rm -f /etc/systemd/system/l4d2-web.service /etc/sudoers.d/l4d2-web
	sudo systemctl daemon-reload
	echo "The web control page is off."
}

check() {
	local bad=0 f log errors
	say "Checking the server"
	if systemctl is-active --quiet "$SERVICE"; then echo "OK    server is running"
	else echo "FAIL  server is not running (see: ./l4d2.sh logs)"; bad=1; fi
	if [ -n "$(ss -Hlun "sport = :$PORT")" ]; then echo "OK    listening on UDP port $PORT"
	else echo "FAIL  nothing is listening on UDP port $PORT"; bad=1; fi
	for f in left4dhooks l4d_CreateSurvivorBot l4dmultislots l4d2_rescue_vehicle_multi l4d2_transition_info_fix \
		l4d2_fix_changelevel l4d2_clear_bodies l4d2_challenge l4d2_password l4d2_mapvote l4d2_matchlog; do
		if [ -f "$SM/plugins/$f.smx" ]; then echo "OK    $f is installed"
		else echo "FAIL  $f is missing"; bad=1; fi
	done
	python3 -I "$HERE/l4d2kit/cli.py" version "$INSTALL_DIR" || true
	log="$(sudo journalctl -u "$SERVICE" -b --no-pager -o cat)"
	if grep -qF '[l4dtoolz] unlock' <<<"$log"; then echo "OK    L4DToolZ loaded"
	else echo "?     no L4DToolZ message in the log; 8 players may not be able to join"; fi
	errors="$(find "$SM/logs" -name 'errors_*.log' -mtime -1 2>/dev/null | sort | tail -n 1)"
	if [ -n "$errors" ]; then echo "?     SourceMod logged errors, latest in $errors:"; tail -n 5 "$errors"; fi
	return "$bad"
}
