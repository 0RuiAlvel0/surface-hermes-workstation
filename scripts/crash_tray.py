#!/usr/bin/python3.12
"""Hermes crash tray indicator (StatusNotifierItem).

Shows a red "!" badge in the GNOME top bar when there are unhandled crash
reports in the crash inbox, and a green check when there are none. Polls the
inbox every few seconds; changing the icon is the only signal, so you can
glance up and know whether to go ask Hermes in guake.

Runs under the user's systemd session service `hermes-crash-tray.service`.
No dependencies beyond Gio/Gio (already present) and the ubuntu-appindicators
GNOME extension (already enabled).
"""

import fcntl
import os
import gi

gi.require_version("Gio", "2.0")
gi.require_version("GLib", "2.0")
from gi.repository import Gio, GLib  # noqa: E402

INBOX = os.path.expanduser("~/.local/share/hermes/crashes/inbox")
BUS_NAME = "org.hermes.CrashIndicator"
OBJ_PATH = "/StatusNotifierItem"
IFACE = "org.kde.StatusNotifierItem"
WATCHER_NAME = "org.kde.StatusNotifierWatcher"
WATCHER_PATH = "/StatusNotifierWatcher"
POLL_SECONDS = 5
# Re-announce the icon periodically so the shell rebuilds it if it attached
# our item before our properties were readable (that shows up as a "…").
ICON_REASSERT_SECONDS = 15

INTROSPECTION_XML = """
<node>
  <interface name="org.kde.StatusNotifierItem">
    <property name="Category" type="s" access="read"/>
    <property name="Id" type="s" access="read"/>
    <property name="Title" type="s" access="read"/>
    <property name="Status" type="s" access="read"/>
    <property name="IconName" type="s" access="read"/>
    <property name="ItemIsMenu" type="b" access="read"/>
    <property name="Menu" type="o" access="read"/>
    <property name="ToolTip" type="(sa(iiay)ss)" access="read"/>
    <signal name="NewIcon"/>
  </interface>
</node>
"""


def pending_count():
    try:
        return len([f for f in os.listdir(INBOX) if f.endswith(".txt")])
    except FileNotFoundError:
        return 0


class Indicator:
    def __init__(self):
        self.count = -1
        self.registered = False
        self.conn = Gio.bus_get_sync(Gio.BusType.SESSION, None)
        self._lock_singleton()
        self.unique_name = self.conn.get_unique_name()
        self.item_id = f"{self.unique_name}@/StatusNotifierItem"
        self.node = Gio.DBusNodeInfo.new_for_xml(INTROSPECTION_XML)
        self.conn.register_object(
            OBJ_PATH,
            self.node.interfaces[0],
            self._on_method_call,
            self._on_get_property,
            None,
        )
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
        lock_path = os.path.join(GLib.get_user_runtime_dir(), "hermes-crash-tray.lock")
        self._lock = open(lock_path, "w")
        try:
            fcntl.flock(self._lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError:
            print("another hermes-crash-tray is running; exiting.", flush=True)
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
        except Exception as exc:  # watcher not up yet; retried on next poll
            print(f"register deferred: {exc}", flush=True)

    def _check_registration(self):
        """Self-heal: the appindicator extension's watcher can drop an item when
        gnome-shell or the extension reloads (the login race), leaving the name
        owned but the icon absent. Re-register if we fell out of its list."""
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

    def _reassert_icon(self):
        """Re-announce the icon so the shell rebuilds it.

        At login the appindicator extension can attach our item while its
        properties are not readable yet, so it ends up with no gicon; St then
        paints its fallback icon (`image-loading-symbolic`, literally three
        dots in Yaru). Because a crash count of zero never changes, no later
        signal makes the extension retry, so the "…" sits there all session.
        Re-emitting the icon properties forces that retry and clears it.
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
                        "IconName": props["IconName"],
                        "Status": props["Status"],
                        "ToolTip": props["ToolTip"],
                    },
                    [],
                ),
            ),
        )
        self.conn.emit_signal(None, OBJ_PATH, IFACE, "NewIcon", None)
        return True

    def _props(self):
        n = self.count
        alert = n > 0
        icon = "emblem-important" if alert else "emblem-default"
        desc = (
            f"{n} pending crash report(s) — ask Hermes in guake"
            if alert
            else "No pending crashes"
        )
        return {
            "Category": GLib.Variant("s", "ApplicationStatus"),
            "Id": GLib.Variant("s", BUS_NAME),
            "Title": GLib.Variant("s", "Hermes crash watch"),
            "Status": GLib.Variant("s", "Active"),
            "IconName": GLib.Variant("s", icon),
            "ItemIsMenu": GLib.Variant("b", False),
            "Menu": GLib.Variant("o", "/NO_DBUSMENU"),
            "ToolTip": GLib.Variant(
                "(sa(iiay)ss)", ("", [], "Hermes crash watch", desc)
            ),
        }

    def _on_get_property(self, conn, sender, path, iface, name):
        return self._props().get(name)

    def _on_method_call(self, conn, sender, path, iface, method, params, invocation):
        invocation.return_dbus_error(
            "org.freedesktop.DBus.Error.UnknownMethod", f"No method {method}"
        )

    def _update(self, force=False):
        if not self.registered:
            self._register()
        else:
            self._check_registration()
        n = pending_count()
        if not force and n == self.count:
            return True
        self.count = n
        props = self._props()
        changed = {
            "IconName": props["IconName"],
            "Title": props["Title"],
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
        return True

    def run(self):
        GLib.timeout_add_seconds(POLL_SECONDS, self._update)
        GLib.timeout_add_seconds(ICON_REASSERT_SECONDS, self._reassert_icon)
        GLib.MainLoop().run()


if __name__ == "__main__":
    Indicator().run()
