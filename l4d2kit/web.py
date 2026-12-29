"""The web server: who may connect, logging in, and sending files and data."""
import hashlib, hmac, ipaddress, json, os, re, secrets, sys, threading, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

from .conf import HERE, UserError

TAILSCALE = ipaddress.ip_network("100.64.0.0/10")
SESSION_SECONDS = 12 * 3600
WEB = os.path.join(HERE, "web")
TYPES = {".html": "text/html; charset=utf-8", ".css": "text/css; charset=utf-8",
         ".js": "text/javascript; charset=utf-8", ".ttf": "font/ttf"}
POLICY = ("default-src 'none'; script-src 'self'; style-src 'self'; font-src 'self'; connect-src 'self'; "
          "img-src data:; form-action 'self'; frame-ancestors 'none'; base-uri 'none'")


class Auth:
    def __init__(self, password):
        self.digest = hashlib.sha256(password.encode()).digest()
        self.lock, self.sessions, self.failures = threading.Lock(), {}, {}

    def login(self, ip, password):
        now = time.monotonic()
        with self.lock:
            recent = [t for t in self.failures.get(ip, []) if now - t < 300]
            if len(recent) >= 8:
                raise UserError("Too many wrong passwords. Try again in 5 minutes.")
            if not hmac.compare_digest(hashlib.sha256(password.encode()).digest(), self.digest):
                self.failures[ip] = recent + [now]
                raise UserError("Wrong password. Run ./l4d2.sh web on the server to see it.")
            self.failures.pop(ip, None)
            token = secrets.token_urlsafe(32)
            self.sessions = {t: end for t, end in self.sessions.items() if end > now}
            self.sessions[token] = now + SESSION_SECONDS
            return token

    def valid(self, token):
        with self.lock:
            return self.sessions.get(token, 0) > time.monotonic()

    def logout(self, token):
        with self.lock:
            self.sessions.pop(token, None)


def allowed(ip):
    addr = ipaddress.ip_address(ip)
    return addr.is_private or addr.is_loopback or (addr.version == 4 and addr in TAILSCALE)


def static_files():
    """Address -> file, for everything in the web folder. Nothing else can be downloaded."""
    found = {}
    for folder, _, names in os.walk(WEB):
        for name in names:
            path = os.path.join(folder, name)
            if os.path.splitext(name)[1] in TYPES:
                found["/" + os.path.relpath(path, WEB).replace(os.sep, "/")] = path
    found["/"] = found.pop("/index.html")
    return found


class Handler(BaseHTTPRequestHandler):
    """Set auth, files, get and post before use. get and post map an address to a function."""
    auth, files, get, post = None, {}, {}, {}
    timeout = 20
    server_version, sys_version = "l4d2-web", ""

    def log_message(self, *args):
        pass

    def reply(self, status, body, kind="application/json", headers=(), cache="no-store"):
        if not isinstance(body, bytes):
            body = json.dumps(body).encode()
        self.send_response(status)
        for k, v in (("Content-Type", kind), ("Content-Length", str(len(body))), ("Cache-Control", cache),
                     ("X-Content-Type-Options", "nosniff"), ("Referrer-Policy", "no-referrer"),
                     ("Content-Security-Policy", POLICY), *headers):
            self.send_header(k, v)
        self.end_headers()
        self.wfile.write(body)

    def token(self):
        m = re.search(r"(?:^|;\s*)l4d2=([\w-]+)", self.headers.get("Cookie", ""))
        return m.group(1) if m else ""

    def answer(self, routes):
        if not allowed(self.client_address[0]):
            return self.reply(403, {"error": "This page is only available on the server's own network."})
        path = self.path.split("?")[0]
        # The page itself holds nothing private. Everything else needs a login.
        if self.command == "GET" and path in self.files:
            with open(self.files[path], "rb") as f:
                body = f.read()
            cache = "private, max-age=604800" if path.endswith(".ttf") else "no-store"
            return self.reply(200, body, TYPES[os.path.splitext(self.files[path])[1]], cache=cache)
        action = routes.get(path)
        if not action:
            return self.reply(404, {"error": "Not found"})
        if path != "/api/login" and not self.auth.valid(self.token()):
            return self.reply(401, {"error": "Log in first"})
        try:
            action(self)
        except UserError as e:
            self.reply(400, {"error": str(e)})
        except (BrokenPipeError, ConnectionResetError, TimeoutError):
            self.close_connection = True
        except Exception as e:
            print(f"{path}: {type(e).__name__}: {e}", file=sys.stderr, flush=True)
            self.reply(500, {"error": "Something went wrong on the page. See: journalctl -u l4d2-web"})

    def do_GET(self):
        self.answer(self.get)

    def do_POST(self):
        # Only this page itself may send commands, never another website open in the same browser.
        origin = self.headers.get("Origin")
        if self.headers.get_content_type() != "application/json" or \
                (origin and origin.split("://", 1)[-1] != self.headers.get("Host")):
            return self.reply(403, {"error": "Request refused"})
        self.answer(self.post)

    def body(self):
        try:
            size = int(self.headers.get("Content-Length", 0))
            if not 0 <= size <= 16384:
                raise ValueError
            data = json.loads(self.rfile.read(size) or b"{}")
        except ValueError:
            raise UserError("The page sent something unreadable")
        if not isinstance(data, dict):
            raise UserError("The page sent something unreadable")
        return data


class Server(ThreadingHTTPServer):
    daemon_threads = True
