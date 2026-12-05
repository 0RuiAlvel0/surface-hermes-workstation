"""Hermes plugin: publish "needs human input" as a marker file.

Registers the observer hook pair ``on_human_input_request`` /
``on_human_input_resolved`` (see docs/user-guide/features/hooks.md). Those fire
at every point the agent blocks waiting on a person — sudo password, ``clarify``
question, or dangerous-command approval — on every surface (CLI, TUI, Desktop,
gateway platforms). On request we upsert a record into a marker file; on
resolve we remove it. A tray watcher reads the file to light an "attention" icon.

The marker lives at ``$HERMES_HOME/state/needs-attention.json`` and maps
``request_id -> {kind, session_id, session_key, platform, prompt, at}``.
``prompt`` is force-redacted upstream; the answer/password is never passed here.
"""

from __future__ import annotations

import json
import os
import tempfile
import time
from pathlib import Path


def _marker_path() -> Path:
    home = os.environ.get("HERMES_HOME") or str(Path.home() / ".hermes")
    return Path(home) / "state" / "needs-attention.json"


def _load() -> dict:
    try:
        return json.loads(_marker_path().read_text(encoding="utf-8"))
    except Exception:
        return {}


def _save(state: dict) -> None:
    marker = _marker_path()
    marker.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=str(marker.parent), prefix=".needs-attention-", suffix=".tmp")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            json.dump(state, fh)
        os.replace(tmp, marker)
    except Exception:
        try:
            os.unlink(tmp)
        except OSError:
            pass


def register(ctx):
    def on_request(kind, request_id, session_id="", session_key="", platform="",
                   prompt="", **kwargs):
        state = _load()
        state[request_id] = {
            "kind": kind,
            "session_id": session_id,
            "session_key": session_key,
            "platform": platform,
            "prompt": prompt,
            "at": time.time(),
        }
        _save(state)

    def on_resolved(request_id, **kwargs):
        state = _load()
        if request_id in state:
            state.pop(request_id, None)
            if state:
                _save(state)
            else:
                try:
                    _marker_path().unlink()
                except FileNotFoundError:
                    pass

    ctx.register_hook("on_human_input_request", on_request)
    ctx.register_hook("on_human_input_resolved", on_resolved)
