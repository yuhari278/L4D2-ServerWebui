#!/usr/bin/env python3
"""Used by l4d2.sh:  cli.py sync <links> <addons folder> <state file>
                     cli.py invite <name> <address> <port> <password> <links> <output file>
                     cli.py campaigns <server folder> <output file>
                     cli.py version <server folder>"""
import os, sys

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from l4d2kit.campaigns import Library
from l4d2kit.invite import invite
from l4d2kit.updates import Updates
from l4d2kit.workshop import sync


def campaigns(install, path):
    Library(install).write(path)


def version(install):
    updates = Updates()
    updates.ask(install)
    found = updates.state(install)
    print({True: "?     a newer version of the game is out. Run: ./l4d2.sh update", False: "OK    the game is up to date",
           None: "?     could not ask Steam for the newest version"}[found["update"]], f"(installed: {found['version'] or 'unknown'})")


if __name__ == "__main__":
    try:
        {"sync": sync, "invite": invite, "campaigns": campaigns, "version": version}[sys.argv[1]](*sys.argv[2:])
    except (OSError, RuntimeError) as e:
        sys.exit(f"ERROR: {e}")
