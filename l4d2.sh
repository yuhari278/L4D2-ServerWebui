#!/usr/bin/env bash
# Left 4 Dead 2 dedicated server for playing co-op with friends, for Debian and Ubuntu.
# The work is done by the files in the scripts folder.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVICE="l4d2"
STEAMCMD_DIR="$HOME/steamcmd"
APP_ID=222860

for part in common settings backup install configure friends services; do
	# shellcheck source=/dev/null
	. "$HERE/scripts/$part.sh"
done

usage() {
	cat <<'TXT'
Usage: ./l4d2.sh <command>
  setup      answer a few questions to create your settings
  install    install everything and start the server
  settings   apply changes made in settings.conf (restarts the server if it is on)
  update     update the game and plugins (saves a copy of the plugins first)
  plugins    reinstall only the plugins (saves a copy first)
  restore    go back to the last saved copy of the plugins (shows what changes and asks first)
  maps       download or update your Workshop maps (restarts the server if it is on)
  invite     create invite.html, a page with buttons for your friends
  web        turn on the web control page and show its address and password
  web-off    turn the web control page off
  check      check that everything is working
  logs       show live server output (Ctrl+C to leave)
  start | stop | restart
TXT
}

main() {
	local cmd="${1:-}"
	case "$cmd" in setup|install|settings|live|update|plugins|restore|maps|invite|web|web-off|check|logs|start|stop|restart) ;; *) usage; exit 1 ;; esac
	[ "$(id -u)" -ne 0 ] || die "Run this as your normal user, not root. It uses sudo only when needed."
	if [ "$cmd" = setup ]; then setup; return; fi
	load_settings
	TMP="$(mktemp -d)"
	case "$cmd" in install|update|plugins|restore|settings|maps) hold_lock ;; esac
	case "$cmd" in
		install|update)
			echo "Enter your sudo password if asked. You won't be asked again during the download."
			sudo -v || die "sudo is needed to install"
			# Renew sudo while the long download runs. Stops when this script does.
			( while kill -0 $$ 2>/dev/null && sudo -n true 2>/dev/null; do sleep 50; done ) >/dev/null 2>&1 9>&- &
			KEEPALIVE=$!
			if [ "$cmd" = update ]; then need_installed; else install_packages; fi
			fetch_mods; save_backup
			local was_off=1
			if systemctl is-active --quiet "$SERVICE"; then was_off=0; sudo systemctl stop "$SERVICE"; fi
			install_game; put_mods; write_settings; install_service
			if [ -n "$WORKSHOP" ]; then sync_maps || warn "Some maps did not download. Try again with: ./l4d2.sh maps"; write_campaigns; fi
			sudo systemctl start "$SERVICE"
			echo "Waiting 45 seconds for the map to load..."; sleep 45
			if ! check; then
				[ "$cmd" != update ] || warn "To go back to the plugins from before this update, run: ./l4d2.sh restore"
				die "Something needs attention, see above."
			fi
			if [ "$cmd" = update ] && [ "$was_off" = 1 ]; then
				sudo systemctl stop "$SERVICE"
				say "Updated. The server was off before, so it is off again."
				return 0
			fi
			say "Done. Join from the L4D2 console with:  connect <server address>:$PORT"
			;;
		settings) need_installed; build_own_plugins; write_settings; refresh_page; apply_autostart; restart_if_running ;;
		plugins)
			need_installed; fetch_mods; save_backup
			local was_on=0
			if systemctl is-active --quiet "$SERVICE" 2>/dev/null; then was_on=1; sudo systemctl stop "$SERVICE"; fi
			put_mods; write_settings
			if [ "$was_on" = 1 ]; then sudo systemctl start "$SERVICE"; echo "Server started."; fi
			;;
		restore)  need_installed; restore_backup "${@:2}" ;;
		live)     need_installed; write_live ;;   # used by the control page
		maps)
			need_installed
			[ -n "$WORKSHOP" ] || die "Set WORKSHOP in settings.conf first"
			local ok=0; sync_maps || ok=$?
			# 4 means some items failed but the rest are ready to use.
			if [ "$ok" != 0 ] && [ "$ok" != 4 ]; then die "Maps were not updated"; fi
			write_campaigns
			refresh_page
			restart_if_running
			;;
		invite)   make_invite ;;
		web)      need_installed; install_web ;;
		web-off)  remove_web ;;
		check)    need_installed; check ;;
		logs)     sudo journalctl -u "$SERVICE" -n 100 -f -o cat ;;
		*)        sudo systemctl "$cmd" "$SERVICE" ;;
	esac
}

main "$@"
