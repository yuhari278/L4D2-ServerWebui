# Send friends a link

Instead of sending `invite.html` as a file, you can show it at a secret web address. The link stays the same,
and the page updates itself when you change the maps, password or server name.

This is optional. It needs a web server with a domain name and HTTPS that's already reachable from the internet.
The example uses [Caddy](https://caddyserver.com), but any web server works.

**The page shows your server's password.** That's why the address contains a long random key. Anyone with the
link can read the page, so send it privately.

## 1. Make a folder for the page

It must hold only this page. Never let a web server show the `l4d2-server` folder itself, because it contains
your passwords.

```bash
sudo install -d -o "$USER" /srv/l4d2-invite
```

In `settings.conf`, set the folder and check that `SERVER_ADDRESS` is filled in:

```
INVITE_FOLDER="/srv/l4d2-invite"
```

Create the page. From now on it's copied to that folder whenever it changes:

```bash
./l4d2.sh invite
```

## 2. Make a random key

```bash
openssl rand -hex 12
```

Use the result in place of `KEY` below.

## 3. Show the folder at the secret address

Add this inside your site's block in the Caddyfile:

```
redir /l4d2-KEY /l4d2-KEY/
handle /l4d2-KEY/* {
	uri strip_prefix /l4d2-KEY
	root * /srv/l4d2-invite
	header Cache-Control no-store
	header X-Robots-Tag noindex
	header Referrer-Policy no-referrer
	file_server
}
```

If the site has a `handle { … }` block without a path, put this above it.

If Caddy runs in Docker, `root` must be the folder's path **inside** the container, so the folder has to be shared
with it.

Back up your Caddyfile first, check the new one with `caddy validate`, then reload Caddy.

## 4. Put the link on the control page

Save the full address, with `https://` and the `/` at the end, in a file called `invite-link.txt` next to
`l4d2.sh`:

```bash
(umask 077; echo "https://your-domain.example/l4d2-KEY/" > invite-link.txt)
```

Refresh the control page. It now has a **Copy invite link** button.

## Change the link

If the link gets out, make a new key and repeat steps 3 and 4 with it. Then change the password under **Settings**,
because the old page showed it.
