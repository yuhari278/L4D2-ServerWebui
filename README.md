# L4D2 server kit

Run your own Left 4 Dead 2 co-op server for up to 8 friends (or 16), and control it from a web page.

![The Play page with the campaign posters](docs/images/play.jpg)

- **Play:** see each campaign's poster and chapters, pick one, and start it. The server turns on if it's off.
- **Easy to join:** friends open one page, click to get the maps, and click to join. No files to move.
- **Custom maps:** paste Steam Workshop links and the server downloads them.
- **Your kind of hard:** zombies, special infected and Tanks grow with the number of players, or stay at an amount you set.
- **Vote for the next map:** players type `!mapvote` in chat and pick a campaign together. After a finale the
  credits play to the end, the next campaign starts, and everyone votes to stay or play another one.
- **Monthly recap:** who shot their friends the most, everyone's stats from headshots to startled Witches, and every
  match you played.
- **Clean floors:** dead zombies fade out for everyone. Players install nothing.
- **Private:** new friends type the password in chat once, and the server remembers them.
- **Sleeps when empty, wakes on join:** it stops after 30 minutes with nobody playing, and turns on again when a
  friend clicks Join.
- **Safe to update:** the page says when a game update is out, plugin versions are fixed, and one command puts the
  old plugins back.

## Start here

You need a 64-bit Intel or AMD machine with Debian or Ubuntu, about 20 GB of free disk space, and a user
that can use `sudo`. Get this folder onto that machine, open a terminal in it, and run:

```bash
./l4d2.sh setup
```

```bash
./l4d2.sh install
```

```bash
./l4d2.sh web
```

The first asks four questions, the second installs everything, and the third prints the address and
password of your control page.

**New to this?** Follow the [step-by-step setup guide](docs/setup.md). It also covers opening the port on
your router, inviting friends and fixing common problems.

## Commands

| Command | What it does |
|---|---|
| `./l4d2.sh setup` | Create your settings by answering a few questions |
| `./l4d2.sh install` | Install everything and start the server |
| `./l4d2.sh web` / `web-off` | Turn the control page on or off |
| `./l4d2.sh settings` | Apply changes you made in `settings.conf` |
| `./l4d2.sh maps` | Download or update your Workshop maps |
| `./l4d2.sh invite` | Create the page for your friends |
| `./l4d2.sh update` | Update after a game update. Saves a copy of the plugins first |
| `./l4d2.sh restore` | Go back to the last saved copy of the plugins. Shows what changes and asks first |
| `./l4d2.sh plugins` | Reinstall only the plugins |
| `./l4d2.sh check` | Check that everything works |
| `./l4d2.sh logs` | Show live output |
| `./l4d2.sh start` / `stop` / `restart` | Control the server |

`settings` and `maps` restart the server if it's on.

## Settings

Change these on the control page, or in `settings.conf`. Every setting is explained in
[settings.example.conf](settings.example.conf).

**Zombies and Tanks** can be automatic or manual, and change without a restart on the control page:

- `ZOMBIE_MODE="manual"` always uses `ZOMBIE_PERCENT`, from 50 to 250. 100 is the normal game.
- `ZOMBIE_MODE="auto"` grows with the group. `CHALLENGE` sets how much. On Normal difficulty:

| Survivors | Zombies at once (full / light) | Tank health (full / light) |
|---|---|---|
| 4 | 30 | 4000 |
| 6 | 45 / 38 | 6000 / 5000 |
| 8 | 60 / 45 | 8000 / 6000 |

Zombies at once never go above 80. Some maps set their own limits, which win over this.

**Special infected** have their own setting, `SPECIALS`. The normal game allows 1 to 3 at once, even for 8
players. `auto` grows with the group, up to twice as many with 8. You can also pick 100, 150, 200 or 300 percent.

**Map votes:** anyone can type `!mapvote` in chat, or `!mapvote parish`, to vote for another campaign. After a
finale, the credits and statistics always play to the end. Then the next official campaign starts, instead of going
back to the lobby. Once everyone is in, a menu asks if you want to stay or play another campaign. Turn both off with
`MAP_VOTE="off"`.

**Monthly recap:** the server writes down each chapter: who played, how it ended, the friendly fire, and
everyone's stats. See it on the **Recap** page, where one button copies it as text for your group chat. Turn it off
with `MATCH_LOG="off"`.

![The Recap page](docs/images/recap.png)

`settings` and `update` rewrite the game's `server.cfg`. Put your own server commands in
`left4dead2/cfg/custom.cfg`, which is left alone.

## Keep it safe

- **Forward only UDP 27015** on your router. Never forward TCP 27015 (remote commands) or the control
  page's port.
- The control page answers only your home network, or a VPN such as Tailscale.
- `settings.conf`, `invite.html` and `invite-link.txt` hold your passwords or private links. Git ignores
  them. **If you upload this folder another way, leave them out.**
- The recap keeps names and Steam IDs in `left4dead2/addons/sourcemod/data/l4d2_matches` on your server. Only people
  with the control page's password can see it. Delete a month's file to forget it.
- While the game is off, the control page answers on the game's own port, UDP 27015, so a friend can turn it on by
  joining. It only says what the server is called, and it can only start the game. Turn it off with
  `WAKE_ON_JOIN="off"`.
- Copies made before an update are in the `backups` folder of the game server. They hold passwords, so only your
  user can read them.
- The control page asks Steam a few times a day whether the game has an update. It sends only the game's version.
- Turning on the control page lets your user start, stop and restart the game server, and nothing else,
  without a sudo password.

## How it's organised

Each part does one job, so you can change one without reading the rest.

| Where | What's inside |
|---|---|
| `l4d2.sh` | The commands above |
| `scripts/` | What the commands do: `settings`, `backup`, `install`, `configure`, `friends`, `services` |
| `webui.py` | Starts the control page |
| `l4d2kit/` | The control page's server, in Python with nothing to install |
| `web/` | The control page itself: one HTML file, one CSS file, and a small script for each part in `web/js/` |
| `plugins/` | Five SourceMod plugins made for this kit: fading bodies, extra challenge, password, map votes, match log |
| `tests/` | Checks that run without the game |
| `docs/` | The setup guide and how to get an invite link |

Some places to start:

- **Colours and fonts:** the top of `web/style.css`.
- **A new button or address on the page:** a function in `l4d2kit/api.py`, then a script in `web/js/`.
- **A new setting:** `settings.example.conf`, a check in `scripts/settings.sh`, its use in
  `scripts/configure.sh`, and to show it on the page, `l4d2kit/conf.py` and `web/index.html`.
- **The invite page:** `l4d2kit/invite.html`.
- **Your own plugin:** put the `.sp` file in `plugins/` and run `./l4d2.sh settings`.

After a change, run the checks. The second one downloads and builds every plugin in a temporary folder:

```bash
python3 -m unittest discover tests
```

```bash
tests/plugins.sh
```

Campaign pictures and names are read from the game files on your server. The kit doesn't include them. The
screenshots here show some, and they belong to Valve.

What changed in each version is in [CHANGELOG.md](CHANGELOG.md).

## Made with

These are downloaded from their own sites during installation:
[SourceMod and Metamod](https://www.sourcemod.net),
[L4DToolZ](https://github.com/fdxx/l4dtoolz),
[Left 4 DHooks](https://github.com/SilvDev/Left4DHooks) by SilverShot,
[l4dmultislots, l4d2_rescue_vehicle_multi and l4d2_transition_info_fix](https://github.com/fbef0102/L4D1_2-Plugins)
by HarryPotter, sorallll, IA/NanaNana and others, and
[l4d2_fix_changelevel](https://github.com/Target5150/MoYu_Server_Stupid_Plugins) by Lux and Forgetest.

## License

Copyright (C) 2026 the L4D2 server kit authors. This is free software under the
[GNU General Public License, version 3](LICENSE): you can use, change and share it, and if you share a changed
version, it must stay under the same license. It comes with no warranty.

The font in `web/fonts` is IBM Plex Sans Condensed, under its [own license](web/fonts/LICENSE.txt).

This is a fan project. It isn't made or approved by Valve. Left 4 Dead is a trademark of Valve Corporation.
