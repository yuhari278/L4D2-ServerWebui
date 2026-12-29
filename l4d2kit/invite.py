"""Writes the page you send to friends. Its layout is in invite.html."""
import html, ipaddress, os, socket, string, urllib.parse

from .vpk import clean
from .workshop import api, workshop_ids


def map_buttons(ids):
    """(button text, id) for each Workshop link. Works without titles if Steam doesn't answer."""
    names = {}
    try:
        for item in api("GetPublishedFileDetails", ids, "itemcount", 10)["publishedfiledetails"]:
            title, size = clean(item.get("title", "")), int(item.get("file_size") or 0)
            if title:
                names[item["publishedfileid"]] = title + (f" ({size / 1048576:.0f} MB)" if size >= 1 << 20 else "")
    except (OSError, ValueError, KeyError):
        print("Steam didn't answer, so the map buttons have no names. Make the page again later to add them.")
    return [("Get " + names.get(i, "the maps" if len(ids) == 1 else f"map {n}"), i) for n, i in enumerate(ids, 1)]


def numeric(address):
    """The public IPv4 number behind a name. Gives the name back if it can't be looked up."""
    try:
        number = socket.getaddrinfo(address, None, socket.AF_INET)[0][4][0]
        return number if ipaddress.ip_address(number).is_global else address
    except (OSError, UnicodeError):
        return address


def invite(name, address, port, password, links, out):
    # Steam does nothing with a steam://connect link that has a name in it, so use the number.
    # api.py makes the page again when the number behind the name changes.
    address = numeric(address)
    # This link works whether the game is open or closed. It can't carry a password, so the
    # l4d2_password plugin asks new players for it in chat, once.
    join = f"steam://connect/{address}:{port}"
    # Backup that starts the game with the password already set.
    quoted = f'"{password}"' if " " in password else password
    args = (f"+sv_password {quoted} +setinfo pw {quoted} " if password else "") + f"+connect {address}:{port}"
    launch = "steam://run/550//" + urllib.parse.quote(args, safe="") + "/"
    steps = []
    ids = workshop_ids(links)
    if ids:
        how = "Click this" if len(ids) == 1 else f"Click each of these {len(ids)} buttons"
        buttons = "".join(f'<a href="steam://url/CommunityFilePage/{i}">{html.escape(text)}</a>'
                          for text, i in map_buttons(ids))
        steps.append(f'<li><p>Get the maps. {how}, then click <b>Subscribe</b> or <b>Subscribe to all</b> '
                     f'on the page that Steam opens.</p>{buttons}</li>')
        steps.append('<li><p>Open Left 4 Dead 2 and wait at the main menu until the maps finish downloading.</p></li>')
    steps.append(f'<li><p>Join the game. This works with Left 4 Dead 2 open or closed. '
                 f'If your browser asks, allow it to open Steam.</p>'
                 f'<a href="{html.escape(join)}">Join the server</a></li>')
    if password:
        steps.append(f'<li><p>First time only: when you are in the game and can\'t move yet, press <b>Y</b>, '
                     f'type this password and press <b>Enter</b>. Nobody else sees it.</p>'
                     f'<pre>{html.escape(password)}</pre></li>')
    backup = (f'<p class="alt">Join button not working? Close Left 4 Dead 2 completely, then '
              f'<a href="{html.escape(launch)}">start the game and join</a>. '
              f'If Steam asks about launch options, choose to continue.</p>')
    with open(os.path.join(os.path.dirname(__file__), "invite.html"), encoding="utf-8") as f:
        page = string.Template(f.read())
    with open(out, "w", encoding="utf-8") as f:
        f.write(page.substitute(name=html.escape(name), steps="\n".join(steps), backup=backup))
