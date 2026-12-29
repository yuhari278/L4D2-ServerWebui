# Setup guide

From an empty machine to playing with friends. You type about five commands. Most of the wait is
the game downloading.

## What you need

- A machine for the server: 64-bit Intel or AMD (not a Raspberry Pi), with Debian or Ubuntu. It can be an
  old PC, a home server or a rented one. It doesn't need a graphics card.
- About 20 GB of free disk space.
- A normal user on it that can use `sudo`. Don't use root.
- Access to your router's settings, if the server is at home.
- Left 4 Dead 2 on your own PC. The server itself doesn't need a Steam account.

## 1. Get this folder onto the server

Download this project on your PC, unpack it, and rename the folder to `l4d2-server`. In a terminal, go to the folder that **contains**
`l4d2-server`, then run this with your own user name and server address:

```bash
scp -r l4d2-server user@server-address:
```

Connect to the server and go into the folder:

```bash
ssh user@server-address
```

```bash
cd ~/l4d2-server
```

Run the rest of the commands in this guide there. If you see "Permission denied" for `l4d2.sh`, run
`chmod +x l4d2.sh` once.

## 2. Answer a few questions

```bash
./l4d2.sh setup
```

It asks for a server name, a password for your friends, the number of players and your public address.
Leave the address empty if you don't know it. You can change everything later.

## 3. Install

```bash
./l4d2.sh install
```

Type your sudo password when asked. This downloads the game server, adds the plugins and starts it. At the
end it checks itself: every line should say **OK**.

If the download stops halfway, run the same command again. It continues where it can.

## 4. Turn on the control page

```bash
./l4d2.sh web
```

It prints an address such as `http://192.168.1.20:8080` and a password. Open the address on a PC or phone on
the same network. Run the command again any time you forget them.

You can do the rest from the page.

**Firewall:** if the server uses `ufw`, allow your home network. Change the range if yours is different:

```bash
sudo ufw allow from 192.168.0.0/16 to any port 8080 proto tcp
```

**Rented server:** the page doesn't answer the internet, so open it through SSH. Run this on your PC, keep it
open, and visit http://localhost:8080:

```bash
ssh -L 8080:localhost:8080 user@server-address
```

## 5. Let friends in from the internet

In your router's settings, find **port forwarding** and add one rule:

| Protocol | Port | Send to |
|---|---|---|
| UDP | 27015 | your server's local address |

Forward nothing else. If the server uses `ufw`, also run:

```bash
sudo ufw allow 27015/udp
```

**Rented server:** there's no router, but do block **TCP** 27015 in the provider's firewall.

Next, find your public address by searching the web for "what is my IP" at home, and enter it on the control
page under **Settings**, **Public address**. If your address changes often, use a free dynamic DNS name
instead. Many routers can set one up.

## 6. Join it yourself

In L4D2, turn on the developer console in the keyboard and mouse options. Press the `~` key and type:

```
connect server-address:27015
```

At home, use the server's local address. Elsewhere, use the public one.

When you're in, press **Y**, type the password and press **Enter**. Nobody else sees it, and you only do it
once.

## 7. Invite friends

On the control page, open **Settings** and click **Download invite page**. Send that file to your friends.
They open it and follow the buttons: get the maps, then join.

The page contains the password, so send it privately.

Would you rather send a link than a file? See [Send friends a link](invite-link.md).

## 8. Add custom maps

1. Find campaigns in the [Steam Workshop](https://steamcommunity.com/app/550/workshop/) and copy their links.
2. On the control page, open **Maps**, paste one link per line, and click **Download maps**.
3. Send friends the new invite page. A link always shows the newest one.
4. Pick the campaign on the **Play** page.

Some campaigns are split into parts. Add the link of every part, or one collection that has them all. The **Maps**
page tells you if a chapter is missing. Friends need every part too, and the invite page lists them.

Everyone needs the map on their own PC, which is what the buttons on the invite page are for. Only add maps you
trust.

## Playing

Pick a campaign on the **Play** page and click the button below its chapters. If the server is off, that turns
it on too, which takes about a minute. It stops by itself after 30 minutes with nobody playing. Change that
under **Settings**.

When it's off, friends can still join: the server turns on by itself, and the game keeps trying until it's ready.
This works as long as the control page is on.

The **Recap** page shows who shot their friends the most this month. **Copy recap** gives you the text to paste in
your group chat.

To use admin commands in the game, enter your Steam ID under **Settings**. Then type `!admin` in chat.

## Something isn't working

Start with this. It says what's wrong:

```bash
./l4d2.sh check
```

| Problem | Try this |
|---|---|
| The control page doesn't open | Be on the same network or VPN. Run `./l4d2.sh web` again and check the address and firewall. |
| Friends can't connect, but you can | Check the router rule: **UDP** 27015, to the server's local address. Then check the public address in Settings. |
| You can't connect at home with the public address | Many routers don't allow that. Use the local address at home. |
| The Join button does nothing | Refresh the invite page. If it still does nothing, use the second link at the bottom of the page. |
| Steam says "app id specified by server is invalid" | The server is off or can't be reached. Start it on the **Play** page, and check that **Turn on when someone joins** is on under Settings. |
| "Missing map" | That player doesn't have the map yet. They subscribe to it, then wait at the main menu until it finishes downloading. |
| A player can't move | They still have to press **Y** and type the password. |
| A fifth player can't get in | Everyone must join with the invite page or `connect`, not through a lobby. |
| Someone is stuck watching | They type `!join` in chat. |
| The server broke after a game update | Run `./l4d2.sh update`. |
| Something broke after you ran `update` | Run `./l4d2.sh restore`. It puts the old plugins back. |

`./l4d2.sh logs` shows what the server is doing. Press Ctrl+C to leave it.

## Update or remove

The control page tells you when a Left 4 Dead 2 update is out. Then run:

```bash
./l4d2.sh update
```

It saves a copy of the plugins and their settings first, and keeps the last three. If something is wrong
afterwards, this shows what would change and puts the plugins back if you type `yes`. The game itself stays
updated:

```bash
./l4d2.sh restore
```

To use a newer version of this kit, replace its files but keep your `settings.conf`, `invite-link.txt` and
`invite.html`. Then run `./l4d2.sh plugins`. The control page restarts
by itself a few seconds after its files change, so you may have to log in again.

To stop using it, turn off the page and the game server:

```bash
./l4d2.sh web-off
```

```bash
sudo systemctl disable --now l4d2
```

Then you can delete `~/l4d2-dedicated`, `~/steamcmd` and this folder yourself.
