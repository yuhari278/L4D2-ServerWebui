#!/usr/bin/env python3
"""Starts the web control page. Set up by:  ./l4d2.sh web

Usage: webui.py <install dir> <web port>
Uses only Python's standard library. Answers private networks only.
"""
import os, sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from l4d2kit import api, web

if __name__ == "__main__":
    install, port = sys.argv[1], int(sys.argv[2])
    with open(os.path.join(install, "web-password")) as f:
        password = f.read().strip()
    if len(password) < 12:
        sys.exit("web-password is missing or too short")
    api.start(install)
    web.Handler.auth, web.Handler.files = web.Auth(password), web.static_files()
    web.Handler.get, web.Handler.post = api.GET, api.POST
    web.Server(("0.0.0.0", port), web.Handler).serve_forever()
