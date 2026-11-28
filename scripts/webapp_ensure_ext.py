#!/usr/bin/env python3
"""Ensure the "Same-window links" unpacked extension is registered in a Chrome
web-app profile.

Chrome 137+ ignores --load-extension, and loading it over CDP lasts one session,
so the durable route is an entry in <profile>/Default/Preferences, exactly like
the one chrome://extensions writes when you click "Load unpacked". This script
writes that entry, so every webapp profile gets the extension without a manual
click, and re-seeds it if Chrome ever drops it.

    webapp_ensure_ext.py <profile-dir> [...]     # profile-dir = .../webapps/<app>/profile

Safe to run only while that profile's Chrome is NOT running (Chrome rewrites
Preferences on exit). The `webapp` launcher calls it right before launching,
i.e. only when no window of that app is open.
"""

import hashlib
import json
import os
import sys
import time

EXT_PATH = os.path.expanduser(
    os.environ.get("WEBAPP_EXT_PATH", "~/.local/share/webapps/extensions/same-window"))


def unpacked_id(path: str) -> str:
    """Chrome's extension id for an unpacked extension: sha256(absolute path),
    first 16 bytes, hex nibbles remapped 0-9a-f -> a-p."""
    digest = hashlib.sha256(os.path.abspath(path).encode("utf-8")).hexdigest()[:32]
    return "".join(chr(ord("a") + int(c, 16)) for c in digest)


def entry_for(path: str) -> dict:
    # Chrome stores install times as microseconds since 1601-01-01 (Windows
    # epoch). A value from the Unix epoch is read as ~1626 and Chrome marks the
    # extension corrupted/disabled, so the offset matters.
    now = str(int((time.time() + 11644473600) * 1_000_000))
    return {
        "account_extension_type": 0,
        "active_permissions": {
            "api": [], "explicit_host": [], "manifest_permissions": [],
            "scriptable_host": ["<all_urls>"],
        },
        "commands": {},
        "content_settings": [],
        "creation_flags": 38,
        "disable_reasons": [],
        "first_install_time": now,
        "from_webstore": False,
        "granted_permissions": {
            "api": [], "explicit_host": [], "manifest_permissions": [],
            "scriptable_host": ["<all_urls>"],
        },
        "has_started_service_worker": True,
        "incognito_content_settings": [],
        "incognito_preferences": {},
        "install_time_for_action_metric": now,
        "last_update_time": now,
        "location": 4,          # 4 = LOAD_UNPACKED
        "newAllowFileAccess": True,
        "path": os.path.abspath(path),
        "preferences": {},
        "regular_only_preferences": {},
        "service_worker_registration_info": {"version": "1.1.0"},
        "serviceworkerevents": ["runtime.onInstalled"],
        "was_installed_by_default": False,
        "was_installed_by_oem": False,
        "was_pinned_by_default": True,
        "withholding_permissions": False,
    }


def looks_healthy(cur: dict) -> bool:
    """Cheap validity check on an existing entry: right path, not disabled by
    Chrome, and an install time in Chrome's own (1601-epoch) unit. A Unix-epoch
    value here means the entry was written by an older version of this script
    and Chrome will silently disable the extension."""
    if not cur or cur.get("path") != os.path.abspath(EXT_PATH):
        return False
    if cur.get("disable_reasons"):
        return False
    try:
        return int(cur.get("first_install_time", 0)) > 10_000_000_000_000_000
    except Exception:
        return False


def seed(profile_dir: str, force: bool = False) -> str:
    prefs_path = os.path.join(profile_dir, "Default", "Preferences")
    if not os.path.isdir(os.path.dirname(prefs_path)):
        return "no Default/ in %s" % profile_dir
    if not os.path.exists(prefs_path):
        return "no Preferences in %s" % profile_dir
    with open(prefs_path, "r", encoding="utf-8") as fh:
        prefs = json.load(fh)
    settings = prefs.setdefault("extensions", {}).setdefault("settings", {})
    ext_id = unpacked_id(EXT_PATH)
    cur = settings.get(ext_id)
    ui = prefs["extensions"].setdefault("ui", {})
    # Chrome 156 disables an unpacked extension — DISABLE_UNSUPPORTED_DEVELOPER_EXTENSION
    # — unless the profile has Developer mode on. chrome://extensions sets this
    # flag when you flip the toggle; we set it directly so a seeded profile works
    # without the manual step (and the entry written below is never enabled
    # without it).
    if not force and looks_healthy(cur) and ui.get("developer_mode") is True:
        return "already registered (%s)" % ext_id
    ui["developer_mode"] = True
    settings[ext_id] = entry_for(EXT_PATH)
    tmp = prefs_path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as fh:
        json.dump(prefs, fh, separators=(",", ":"))
    os.replace(tmp, prefs_path)
    return "registered (%s)" % ext_id


def main(argv):
    if not os.path.isdir(EXT_PATH):
        print("missing extension folder: %s" % EXT_PATH, file=sys.stderr)
        return 1
    rc = 0
    for prof in argv[1:]:
        try:
            print("%s: %s" % (prof, seed(prof)))
        except Exception as exc:  # never block the launch
            print("%s: failed: %s" % (prof, exc), file=sys.stderr)
            rc = 1
    return rc


if __name__ == "__main__":
    sys.exit(main(sys.argv))
