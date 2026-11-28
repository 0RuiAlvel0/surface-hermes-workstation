#!/usr/bin/python3.12
"""Hermes session tray indicator (StatusNotifierItem + DBusMenu).

States (glanceable in the GNOME top bar; idle hides the icon entirely):

  * ``working``   — a session is actively running a turn: "syncing" emblem.
  * ``attention`` — a session is blocked waiting on YOU (sudo password, clarify
                    question, command approval): red "!" emblem, highlighted.
  * ``down``      — the gateway process is not running: error emblem.
  * ``idle``      — nothing running: Status=Passive, the icon disappears.

Left-click focuses Guake (the Activate method). Right-click opens a menu with
the current status and a "Show Guake" action. GNOME's appindicator extension
does not render SNI tooltips, so the menu is the detail surface.

Signals (read-only, no Hermes source changes): the ``needs-attention`` marker
written by the ``hermes-session-status`` plugin hooks, ``active_agents`` in
gateway_state.json, and the latest message finish_reason in state.db.

Runs under the user systemd service ``hermes-session-tray.service``. No deps
beyond Gio/Gio and the ubuntu-appindicators GNOME extension (already enabled).
"""

import fcntl
import json
import os
import sqlite3
import subprocess
import time
from pathlib import Path

import gi

gi.require_version("Gio", "2.0")
gi.require_version("GLib", "2.0")
from gi.repository import Gio, GLib  # noqa: E402

HOME = Path(os.environ.get("HERMES_HOME") or Path.home() / ".hermes")
MARKER = HOME / "state" / "needs-attention.json"
GATEWAY_STATE = HOME / "gateway_state.json"
DB = HOME / "state.db"

BUS_NAME = "org.hermes.SessionIndicator"
OBJ_PATH = "/StatusNotifierItem"
MENU_PATH = "/MenuBar"
IFACE = "org.kde.StatusNotifierItem"
WATCHER_NAME = "org.kde.StatusNotifierWatcher"
WATCHER_PATH = "/StatusNotifierWatcher"
MENU_IFACE = "com.canonical.dbusmenu"
POLL_SECONDS = 3
# Re-announce the icon periodically so the shell rebuilds it if it attached
# our item before our properties were readable (that shows up as a "…").
ICON_REASSERT_SECONDS = 15

ATTENTION_MAX_AGE_S = 10 * 60
WORKING_FRESHNESS_S = 30 * 60

# Icons must resolve in the ACTIVE icon theme (Yaru on this box). These do.
ICONS = {
    "working": "emblem-synchronizing",
    "attention": "emblem-important",
    "idle": "emblem-documents",
    "down": "dialog-error",
}

SNI_INTROSPECTION_XML = """
<node>
  <interface name="org.kde.StatusNotifierItem">
    <property name="Category" type="s" access="read"/>
    <property name="Id" type="s" access="read"/>
    <property name="Title" type="s" access="read"/>
    <property name="Status" type="s" access="read"/>
    <property name="IconName" type="s" access="read"/>
    <property name="AttentionIconName" type="s" access="read"/>
    <property name="ItemIsMenu" type="b" access="read"/>
    <property name="Menu" type="o" access="read"/>
    <property name="ToolTip" type="(sa(iiay)ss)" access="read"/>
    <method name="Activate">
      <arg type="i" direction="in"/>
      <arg type="i" direction="in"/>
    </method>
    <method name="SecondaryActivate">
      <arg type="i" direction="in"/>
      <arg type="i" direction="in"/>
    </method>
    <signal name="NewIcon"/>
    <signal name="NewToolTip"/>
    <signal name="NewStatus"/>
  </interface>
</node>
"""

MENU_INTROSPECTION_XML = """
<node>
  <interface name="com.canonical.dbusmenu">
    <method name="GetLayout">
      <arg type="i" direction="in" name="parentId"/>
      <arg type="i" direction="in" name="recursionDepth"/>
      <arg type="as" direction="in" name="propertyNames"/>
      <arg type="u" direction="out" name="revision"/>
      <arg type="(ia{sv}av)" direction="out" name="layout"/>
    </method>
    <method name="GetGroupProperties">
      <arg type="ai" direction="in" name="ids"/>
      <arg type="as" direction="in" name="propertyNames"/>
      <arg type="a(ia{sv})" direction="out" name="properties"/>
    </method>
    <method name="GetProperty">
      <arg type="i" direction="in" name="id"/>
      <arg type="s" direction="in" name="name"/>
      <arg type="v" direction="out" name="value"/>
    </method>
    <method name="Event">
      <arg type="i" direction="in" name="id"/>
      <arg type="s" direction="in" name="eventId"/>
      <arg type="v" direction="in" name="data"/>
      <arg type="u" direction="in" name="timestamp"/>
    </method>
    <method name="EventGroup">
      <arg type="a(isvu)" direction="in" name="events"/>
      <arg type="ai" direction="out" name="idErrors"/>
    </method>
    <method name="AboutToShow">
      <arg type="i" direction="in" name="id"/>
      <arg type="b" direction="out" name="needUpdate"/>
    </method>
    <method name="AboutToShowGroup">
      <arg type="ai" direction="in" name="ids"/>
      <arg type="ai" direction="out" name="updatesNeeded"/>
      <arg type="ai" direction="out" name="idErrors"/>
    </method>
    <property name="Version" type="u" access="read"/>
    <property name="TextDirection" type="s" access="read"/>
    <property name="Status" type="s" access="read"/>
    <property name="IconThemePath" type="as" access="read"/>
    <signal name="LayoutUpdated">
      <arg type="u" name="revision"/>
      <arg type="i" name="parent"/>
    </signal>
    <signal name="ItemsPropertiesUpdated">
      <arg type="a(ia{sv})" name="updatedProps"/>
      <arg type="a(ias)" name="removedProps"/>
    </signal>
  </interface>
</node>
"""

STATUS_ID = 1
DETAIL_ID = 2
SEP_ID = 3
GUAKE_ID = 4


# ---------------------------------------------------------------- state probe

def _gateway_pid_alive() -> bool:
    try:
        data = json.loads(GATEWAY_STATE.read_text(encoding="utf-8"))
        pid = int(data.get("pid") or 0)
    except Exception:
        return False
    if pid <= 0:
        return False
    try:
        os.kill(pid, 0)
        return True
    except (OSError, ProcessLookupError):
        return False


def _gateway_active_agents() -> int:
    try:
        data = json.loads(GATEWAY_STATE.read_text(encoding="utf-8"))
        return int(data.get("active_agents") or 0)
    except Exception:
        return 0


def _attention_payload():
    try:
        state = json.loads(MARKER.read_text(encoding="utf-8"))
    except Exception:
        return None
    if not isinstance(state, dict) or not state:
        return None
    now = time.time()
    fresh = [v for v in state.values() if isinstance(v, dict)
             and now - float(v.get("at") or 0) <= ATTENTION_MAX_AGE_S]
    if not fresh:
        return None
    fresh.sort(key=lambda v: float(v.get("at") or 0))
    v = fresh[0]
    return (v.get("kind") or "input", v.get("prompt") or "", len(fresh))


def _db_working():
    working = False
    pending_approval = False
    title = ""
    try:
        con = sqlite3.connect(f"file:{DB}?mode=ro", uri=True, timeout=2)
        con.execute("PRAGMA query_only=ON")
        con.execute("PRAGMA busy_timeout=2000")
        now = time.time()
        rows = con.execute(
            """
            SELECT m.role, m.finish_reason, m.content, s.title, s.last_activity_at
            FROM sessions s
            JOIN messages m ON m.id = (
                SELECT id FROM messages
                WHERE session_id = s.id
                ORDER BY timestamp DESC, id DESC LIMIT 1
            )
            WHERE s.ended_at IS NULL AND s.archived = 0
            """
        ).fetchall()
        con.close()
        for role, finish_reason, content, ttl, last_activity in rows:
            fresh = last_activity and (now - float(last_activity)) <= WORKING_FRESHNESS_S
            if role == "assistant" and finish_reason == "tool_calls" and fresh:
                working = True
                if ttl and not title:
                    title = ttl
            if role == "tool" and content and '"pending_approval"' in str(content):
                pending_approval = True
    except Exception:
        pass
    return working, pending_approval, title


def _current_state():
    if not _gateway_pid_alive():
        return ("down", "Hermes gateway", "Gateway process is not running")

    att = _attention_payload()
    if att is not None:
        kind, prompt, n = att
        tail = f" — {prompt[:100]}" if prompt else ""
        plural = "s" if n > 1 else ""
        return ("attention", "Hermes needs your input",
                f"{n} pending request{plural} ({kind}){tail}")

    working, pending_approval, title = _db_working()
    agents = _gateway_active_agents()
    if working or agents > 0:
        body = f"Working — {title}" if title else "Working on a session"
        return ("working", "Hermes is working", body)
    if pending_approval:
        return ("attention", "Hermes needs your input",
                "A command is waiting for approval")

    return ("idle", "Hermes idle", "No sessions working, nothing waiting")


# ---------------------------------------------------------------- dbusmenu

def _props_variant(props: dict) -> dict:
    """{name: (type, value)} -> {name: GLib.Variant} (native dict for an a{sv})."""
    return {k: GLib.Variant(t, v) for k, (t, v) in props.items()}


def _node(id_, props, children=()):
    """Return a NATIVE (ia{sv}av) tuple: (id, {str: Variant}, [Variant, ...])."""
    return (id_, _props_variant(props),
            [GLib.Variant("(ia{sv}av)", c) for c in children])


class Menu:
    def __init__(self, conn, get_state):
        self.conn = conn
        self.get_state = get_state
        self.revision = 0
        self._last_state = None
        self.node = Gio.DBusNodeInfo.new_for_xml(MENU_INTROSPECTION_XML)
        self.conn.register_object(
            MENU_PATH,
            self.node.interfaces[0],
            self._on_method_call,
            self._on_get_property,
            None,
        )

    def _item_defs(self):
        """[(id, props, [child tuples])] for the current state. Shared by _layout,
        GetGroupProperties, and GetProperty so labels always match."""
        state, title, body = self.get_state()
        items = [
            (STATUS_ID, {"label": ("s", title),
                         "enabled": ("b", False),
                         "visible": ("b", True)}, []),
        ]
        if body:
            items.append((DETAIL_ID, {"label": ("s", body),
                                      "enabled": ("b", False),
                                      "visible": ("b", True)}, []))
        items.append((SEP_ID, {"type": ("s", "separator"),
                               "visible": ("b", True)}, []))
        items.append((GUAKE_ID, {"label": ("s", "Show Guake"),
                                 "enabled": ("b", True),
                                 "visible": ("b", True)}, []))
        return items

    def _props_by_id(self):
        return {i: props for (i, props, _ch) in self._item_defs()}

    def _layout(self):
        children = [_node(i, props, ch) for (i, props, ch) in self._item_defs()]
        return _node(0, {"children-display": ("s", "submenu")}, children)

    def refresh_if_changed(self):
        state = self.get_state()
        if state == self._last_state:
            return
        self._last_state = state
        self.revision += 1
        self.conn.emit_signal(
            None, MENU_PATH, MENU_IFACE, "LayoutUpdated",
            GLib.Variant("(ui)", (self.revision, 0)),
        )

    def _on_get_property(self, conn, sender, path, iface, name):
        if name == "Version":
            return GLib.Variant("u", 3)
        if name == "TextDirection":
            return GLib.Variant("s", "ltr")
        if name == "Status":
            return GLib.Variant("s", "normal")
        if name == "IconThemePath":
            return GLib.Variant("as", [])
        return None

    def _on_method_call(self, conn, sender, path, iface, method, params, invocation):
        if method == "GetLayout":
            parent_id, _depth, _names = params.unpack()
            if parent_id != 0:
                invocation.return_value(GLib.Variant("(u(ia{sv}av))",
                                                     (self.revision, (0, {}, []))))
            else:
                invocation.return_value(
                    GLib.Variant("(u(ia{sv}av))", (self.revision, self._layout())))
            return
        if method == "GetGroupProperties":
            ids, _names = params.unpack()
            by_id = self._props_by_id()
            out = [(i, _props_variant(by_id.get(i, {"enabled": ("b", True),
                                                    "visible": ("b", True)})))
                   for i in ids]
            invocation.return_value(GLib.Variant("(a(ia{sv}))", (out,)))
            return
        if method == "GetProperty":
            i, name = params.unpack()
            prop = self._props_by_id().get(i, {}).get(name)
            if prop is None:
                prop = ("s", "")
            invocation.return_value(GLib.Variant("(v)", (GLib.Variant(*prop),)))
            return
        if method == "Event":
            i, event_id, _data, _ts = params.unpack()
            if i == GUAKE_ID and event_id == "clicked":
                Menu._show_guake()
            invocation.return_value(GLib.Variant("()", ()))
            return
        if method == "EventGroup":
            invocation.return_value(GLib.Variant("(ai)", ([],)))
            return
        if method == "AboutToShow":
            invocation.return_value(GLib.Variant("(b)", (False,)))
            return
        if method == "AboutToShowGroup":
            invocation.return_value(GLib.Variant("(aiai)", ([], [])))
            return
        invocation.return_dbus_error(
            "org.freedesktop.DBus.Error.UnknownMethod", f"No method {method}"
        )

    @staticmethod
    def _show_guake():
        try:
            subprocess.Popen(
                ["guake", "--show"],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )
        except Exception:
            pass


# ---------------------------------------------------------------- SNI item

class Indicator:
    def __init__(self):
        self.state = ""
        self.registered = False
        self.conn = Gio.bus_get_sync(Gio.BusType.SESSION, None)
        self._lock_singleton()
        self.unique_name = self.conn.get_unique_name()
        self.item_id = f"{self.unique_name}@/StatusNotifierItem"
        self.node = Gio.DBusNodeInfo.new_for_xml(SNI_INTROSPECTION_XML)
        self.conn.register_object(
            OBJ_PATH,
            self.node.interfaces[0],
            self._on_method_call,
            self._on_get_property,
            None,
        )
        self.menu = Menu(self.conn, _current_state)
        self._register()
        self._update(force=True)

    def _lock_singleton(self):
        """Enforce a single instance with a runtime lockfile.

        We intentionally do NOT own a well-known bus name. The
        ubuntu-appindicators watcher's startup brute-force scan races our
        name acquisition: if it scans before our well-known name is visible
        it registers the item under our raw unique name, then our explicit
        registration adds a second item under the well-known name -- two
        identical icons. Registering under the unique name makes the scan
        and our registration compute the same item id; a lockfile keeps this
        to one instance instead."""
        lock_path = os.path.join(GLib.get_user_runtime_dir(), "hermes-session-tray.lock")
        self._lock = open(lock_path, "w")
        try:
            fcntl.flock(self._lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError:
            print("another hermes-session-tray is running; exiting.", flush=True)
            raise SystemExit(0)

    def _register(self):
        try:
            self.conn.call_sync(
                WATCHER_NAME,
                WATCHER_PATH,
                WATCHER_NAME,
                "RegisterStatusNotifierItem",
                GLib.Variant("(s)", (self.unique_name,)),
                None,
                Gio.DBusCallFlags.NONE,
                -1,
                None,
            )
            self.registered = True
            print("registered with StatusNotifierWatcher", flush=True)
        except Exception as exc:
            print(f"register deferred: {exc}", flush=True)

    def _check_registration(self):
        """Self-heal: if the extension's watcher dropped our item (a service
        restart can race its stale-item teardown), re-register."""
        try:
            reply = self.conn.call_sync(
                WATCHER_NAME,
                WATCHER_PATH,
                "org.freedesktop.DBus.Properties",
                "Get",
                GLib.Variant("(ss)", (WATCHER_NAME, "RegisteredStatusNotifierItems")),
                GLib.VariantType("(v)"),
                Gio.DBusCallFlags.NONE,
                -1,
                None,
            )
            if self.item_id not in (reply.unpack()[0] or []):
                self._register()
        except Exception:
            pass

    def _props(self):
        state, tip_title, tip_body = _current_state()
        icon = ICONS[state]
        status = {
            "working": "Active",
            "attention": "NeedsAttention",
            "idle": "Active",
            "down": "Active",
        }[state]
        # The extension picks AttentionIconName when Status=NeedsAttention and
        # IconName otherwise; set both so either path resolves.
        return {
            "Category": GLib.Variant("s", "ApplicationStatus"),
            "Id": GLib.Variant("s", BUS_NAME),
            "Title": GLib.Variant("s", "Hermes sessions"),
            "Status": GLib.Variant("s", status),
            "IconName": GLib.Variant("s", icon),
            "AttentionIconName": GLib.Variant("s", ICONS["attention"]),
            "ItemIsMenu": GLib.Variant("b", True),
            "Menu": GLib.Variant("o", MENU_PATH),
            "ToolTip": GLib.Variant("(sa(iiay)ss)", ("", [], tip_title, tip_body)),
        }

    def _on_get_property(self, conn, sender, path, iface, name):
        return self._props().get(name)

    def _on_method_call(self, conn, sender, path, iface, method, params, invocation):
        if method in ("Activate", "SecondaryActivate"):
            Menu._show_guake()
            invocation.return_value(GLib.Variant("()", ()))
            return
        invocation.return_dbus_error(
            "org.freedesktop.DBus.Error.UnknownMethod", f"No method {method}"
        )

    def _reassert_icon(self):
        """Re-announce the icon so the shell rebuilds it.

        At login the appindicator extension can attach our item while its
        properties are not readable yet, so it ends up with no gicon; St then
        paints its fallback icon (`image-loading-symbolic`, literally three
        dots in Yaru) and only an icon signal makes it retry.
        """
        if not self.registered:
            return True
        props = self._props()
        self.conn.emit_signal(
            None,
            OBJ_PATH,
            "org.freedesktop.DBus.Properties",
            "PropertiesChanged",
            GLib.Variant(
                "(sa{sv}as)",
                (
                    IFACE,
                    {
                        "Status": props["Status"],
                        "IconName": props["IconName"],
                        "AttentionIconName": props["AttentionIconName"],
                        "ToolTip": props["ToolTip"],
                    },
                    [],
                ),
            ),
        )
        self.conn.emit_signal(None, OBJ_PATH, IFACE, "NewIcon", None)
        return True

    def _update(self, force=False):
        if not self.registered:
            self._register()
        else:
            self._check_registration()
        state, _t, _b = _current_state()
        if not force and state == self.state:
            self.menu.refresh_if_changed()
            return True
        self.state = state
        props = self._props()
        changed = {
            "Status": props["Status"],
            "IconName": props["IconName"],
            "AttentionIconName": props["AttentionIconName"],
            "ToolTip": props["ToolTip"],
        }
        self.conn.emit_signal(
            None,
            OBJ_PATH,
            "org.freedesktop.DBus.Properties",
            "PropertiesChanged",
            GLib.Variant("(sa{sv}as)", (IFACE, changed, [])),
        )
        self.conn.emit_signal(None, OBJ_PATH, IFACE, "NewIcon", None)
        self.conn.emit_signal(None, OBJ_PATH, IFACE, "NewToolTip", None)
        self.menu.refresh_if_changed()
        return True

    def run(self):
        GLib.timeout_add_seconds(POLL_SECONDS, self._update)
        GLib.timeout_add_seconds(ICON_REASSERT_SECONDS, self._reassert_icon)
        GLib.MainLoop().run()


if __name__ == "__main__":
    Indicator().run()
