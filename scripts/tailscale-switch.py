#!/usr/bin/python3
"""Tailscale switch: tiny GTK4/libadwaita control panel.

Buttons for the two things the tray makes easy: connect/disconnect, and
picking an exit node.

Privilege model: every action is attempted unprivileged first. If tailscaled
refuses (no operator rights), it re-runs through `sudo -A`, which pops a
password dialog via the askpass helper. The password therefore goes
zenity -> sudo, never through this process.
"""

import http.client
import json
import os
import socket
import subprocess
import sys
import time

import gi

gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
from gi.repository import Adw, GLib, Gio, Gtk  # noqa: E402

APP_ID = "local.TailscaleSwitch"
SOCKET = "/var/run/tailscale/tailscaled.sock"
TAILSCALE = "/usr/bin/tailscale"
SUDO = "/usr/bin/sudo"
ASKPASS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "tailscale-askpass")
REFRESH_SECONDS = 4
DENIED = ("access denied", "must be root", "permission denied", "checkprefs")
LOG_PATH = os.path.expanduser("~/.local/share/hermes/logs/tailscale-switch.log")


def log(message):
    """Cheap, best-effort diagnostics: size/layout events and menu rebuilds."""
    try:
        os.makedirs(os.path.dirname(LOG_PATH), exist_ok=True)
        with open(LOG_PATH, "a") as fh:
            fh.write("%s %s\n" % (time.strftime("%H:%M:%S"), message))
    except OSError:
        pass


class UnixHTTPConnection(http.client.HTTPConnection):
    def __init__(self, path, timeout=5):
        super().__init__("local-tailscaled.sock", timeout=timeout)
        self.unix_path = path

    def connect(self):
        sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        sock.settimeout(self.timeout)
        sock.connect(self.unix_path)
        self.sock = sock


def localapi(path):
    """Read-only LocalAPI call. Allowed for any local user."""
    conn = UnixHTTPConnection(SOCKET)
    try:
        conn.request("GET", path)
        resp = conn.getresponse()
        body = resp.read()
        if resp.status != 200:
            raise RuntimeError(body.decode("utf-8", "replace") or resp.reason)
        return json.loads(body)
    finally:
        conn.close()


def run_action(args):
    """Run a mutating tailscale command, escalating only if refused.

    Returns (ok, output) where output is '' on success.
    """
    try:
        proc = subprocess.run([TAILSCALE, *args], capture_output=True, text=True, timeout=30)
    except (OSError, subprocess.TimeoutExpired) as exc:
        return False, str(exc)
    if proc.returncode == 0:
        return True, ""

    output = (proc.stdout + proc.stderr).strip()
    if not any(token in output.lower() for token in DENIED):
        return False, output

    env = dict(os.environ, SUDO_ASKPASS=ASKPASS)
    try:
        proc = subprocess.run([SUDO, "-A", TAILSCALE, *args],
                              capture_output=True, text=True, timeout=120, env=env)
    except (OSError, subprocess.TimeoutExpired) as exc:
        return False, str(exc)
    if proc.returncode == 0:
        return True, ""
    return False, (proc.stdout + proc.stderr).strip()


class Window(Adw.ApplicationWindow):
    def __init__(self, app):
        super().__init__(application=app, title="Tailscale", default_width=420)
        self._updating = False
        self._busy = False

        self.banner = Adw.Banner(revealed=False)
        self.toasts = Adw.ToastOverlay()

        page = Adw.PreferencesPage()

        # --- state ------------------------------------------------------
        state_group = Adw.PreferencesGroup(title="This device")
        self.row_status = Adw.ActionRow(title="Status", subtitle="…")
        self.row_ip = Adw.ActionRow(title="Tailscale IP", subtitle="…")
        self.row_exit = Adw.ActionRow(title="Exit node in use", subtitle="None")
        for row in (self.row_status, self.row_ip, self.row_exit):
            state_group.add(row)
        page.add(state_group)

        # --- primary action ---------------------------------------------
        self.btn_toggle = Gtk.Button(label="Connect")
        self.btn_toggle.add_css_class("pill")
        self.btn_toggle.add_css_class("suggested-action")
        self.btn_toggle.set_size_request(-1, 48)
        self.btn_toggle.connect("clicked", self.on_toggle)

        # --- exit node --------------------------------------------------
        exit_group = Adw.PreferencesGroup(
            title="Exit node",
            description="Routes all internet traffic through the selected machine.",
        )
        self.exit_group = exit_group
        self.row_node = Adw.ComboRow(title="Route through")
        self.model = Gtk.StringList.new(["Loading…"])
        self.row_node.set_model(self.model)
        self.row_node.connect("notify::selected", self.on_node_selected)
        exit_group.add(self.row_node)

        self.row_lan = Adw.ActionRow(title="Allow LAN access",
                                     subtitle="Keep local network reachable while tunnelled")
        self.sw_lan = Gtk.Switch(valign=Gtk.Align.CENTER)
        self.sw_lan.connect("notify::active", self.on_lan_toggled)
        self.row_lan.add_suffix(self.sw_lan)
        self.row_lan.set_activatable_widget(self.sw_lan)
        exit_group.add(self.row_lan)
        page.add(exit_group)

        # --- footer: privilege hint + primary action, never scrolled away -
        self.lbl_hint = Gtk.Label(wrap=True, xalign=0.0)
        self.lbl_hint.add_css_class("dim-label")
        self.lbl_hint.add_css_class("caption")
        self.lbl_hint.set_text("Checking privileges…")

        bottom = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        for side in ("top", "bottom", "start", "end"):
            getattr(bottom, "set_margin_" + side)(12)
        bottom.append(self.lbl_hint)
        bottom.append(self.btn_toggle)

        header = Adw.HeaderBar()
        self.btn_refresh = Gtk.Button(icon_name="view-refresh-symbolic", tooltip_text="Refresh (Ctrl+R)")
        self.btn_refresh.connect("clicked", lambda *_: self.refresh())
        header.pack_end(self.btn_refresh)

        # page lives inside the toast overlay, so toasts are clamped to the
        # content area (above the footer) and can never be clipped by it.
        self.toasts.set_child(page)

        toolbar = Adw.ToolbarView()
        toolbar.add_top_bar(header)
        toolbar.add_top_bar(self.banner)
        toolbar.set_content(self.toasts)
        toolbar.add_bottom_bar(bottom)
        self.set_content(toolbar)

        self.connect("map", self._on_map)
        # A hard floor in logical pixels: a default size is only a one-shot
        # request, so on a monitor where GDK halves the reported logical size
        # the window lands at half height and content falls below the fold.
        # A minimum is re-applied on every layout, so it cannot be lost.
        self.set_size_request(360, 560)
        self.connect("notify::width", lambda *_: self._log_geometry("width"))
        self.connect("notify::height", lambda *_: self._log_geometry("height"))
        self.connect("notify::is-active",
                     lambda w, _p: log("window is-active=%s" % w.get_property("is-active")))
        self.row_node.connect("activated", lambda *_: log("combo row ACTIVATED (click registered)"))

        for action, cb in (("refresh", lambda *_: self.refresh()),
                           ("close", lambda *_: self.close())):
            accel = "win.refresh" if action == "refresh" else "win.close"
            act = Gio.SimpleAction.new(action, None)
            act.connect("activate", cb)
            self.add_action(act)
            app.set_accels_for_action(accel, ["<Control>r" if action == "refresh" else "<Control>w"])

        self._peer_map = {}
        self.refresh()
        GLib.timeout_add_seconds(REFRESH_SECONDS, self._tick)

    # -- helpers ---------------------------------------------------------
    def _log_geometry(self, reason):
        page = self.toasts.get_child()
        w, h = page.get_width(), page.get_height()
        _min, nat, _b, _nb = page.measure(Gtk.Orientation.VERTICAL, max(w, 420))
        try:
            scale = self.get_surface().get_scale() if self.get_surface() else "?"
        except Exception:  # noqa: BLE001
            scale = "?"
        monitors = []
        display = self.get_display()
        for i in range(display.get_monitors().get_n_items()):
            mon = display.get_monitors().get_item(i)
            geo = mon.get_geometry()
            monitors.append("%dx%d@%s scale=%.2f" % (geo.width, geo.height,
                                                     mon.get_connector(), mon.get_scale()))
        log("layout[%s]: window=%dx%d surface_scale=%s page=%dx%d page_natural=%d scroll=%s monitors=%s" %
            (reason, self.get_width(), self.get_height(), scale, w, h, nat, h < nat,
             "; ".join(monitors)))

    def _on_map(self, *_args):
        self._log_geometry("map")
        self._instrument_popovers()

    def _instrument_popovers(self):
        """Log every popover inside the combo row: proves whether the menu opens."""
        found = 0
        stack = [self.row_node]
        while stack:
            widget = stack.pop()
            if isinstance(widget, Gtk.Popover):
                widget.connect("map", lambda *_: log("combo popover: OPEN"))
                widget.connect("unmap", lambda *_: log("combo popover: CLOSE"))
                found += 1
            child = widget.get_first_child()
            while child is not None:
                stack.append(child)
                child = child.get_next_sibling()
        log("combo popovers instrumented: %d" % found)

    def notify_error(self, text):
        self.banner.set_title(text.splitlines()[0][:120] if text else "Action failed")
        self.banner.set_revealed(True)

    def quiet(self):
        self.banner.set_revealed(False)

    def set_busy(self, busy):
        self._busy = busy
        for widget in (self.btn_toggle, self.row_node, self.sw_lan, self.btn_refresh):
            widget.set_sensitive(not busy)

    def _tick(self):
        self._log_geometry("tick")
        if not self._busy:
            self.refresh()
        return True

    # -- actions ---------------------------------------------------------
    def escalate_and_report(self, args, success_msg):
        self.quiet()
        self.set_busy(True)

        def work():
            ok, output = run_action(args)
            GLib.idle_add(finish, ok, output)
            return False

        def finish(ok, output):
            self.set_busy(False)
            if ok:
                self.toasts.add_toast(Adw.Toast.new(success_msg))
                self.refresh()
            else:
                self.notify_error(output or "Action failed")
            return False

        GLib.Thread.new("tailscale-action", work)

    def on_toggle(self, _btn):
        running = self.row_status.get_subtitle() == "Connected"
        if running:
            self.escalate_and_report(["down"], "Disconnected")
        else:
            self.escalate_and_report(["up"], "Connected")

    def on_node_selected(self, row, _param):
        item = self.model.get_string(row.get_selected())
        log("combo selected -> %r (busy=%s updating=%s)" % (item, self._busy, self._updating))
        if self._updating or self._busy:
            return
        if item is None:
            return
        if item == "None":
            self.escalate_and_report(["set", "--exit-node="], "Exit node cleared")
            return
        addr = self._peer_map.get(item, item)
        self.escalate_and_report(["set", f"--exit-node={addr}"], f"Exit node: {item}")

    def on_lan_toggled(self, switch, _param):
        if self._updating or self._busy:
            return
        value = "true" if switch.get_active() else "false"
        self.escalate_and_report(["set", f"--exit-node-allow-lan-access={value}"],
                                 "LAN access " + ("allowed" if value == "true" else "blocked"))

    # -- state -----------------------------------------------------------
    def refresh(self):
        try:
            status = localapi("/localapi/v0/status")
            prefs = localapi("/localapi/v0/prefs")
        except Exception as exc:  # noqa: BLE001
            self.banner.set_title(f"tailscaled unreachable: {exc}")
            self.banner.set_revealed(True)
            return

        self.quiet()
        self._updating = True
        try:
            backend = status.get("BackendState", "Unknown")
            connected = backend == "Running"
            self.row_status.set_subtitle("Connected" if connected else backend)
            ips = (status.get("Self") or {}).get("TailscaleIPs") or []
            self.row_ip.set_subtitle(ips[0] if ips else "—")

            use = status.get("ExitNodeStatus") or {}
            exit_id = use.get("ID") or ""
            exit_online = use.get("Online")
            if exit_id:
                name = self._name_for_id(exit_id) or "unknown"
                self.row_exit.set_subtitle(name + ("" if exit_online is not False else " (offline)"))
            else:
                self.row_exit.set_subtitle("None")

            if connected:
                self.btn_toggle.set_label("Disconnect")
                self.btn_toggle.remove_css_class("suggested-action")
                self.btn_toggle.add_css_class("destructive-action")
            else:
                self.btn_toggle.set_label("Connect")
                self.btn_toggle.remove_css_class("destructive-action")
                self.btn_toggle.add_css_class("suggested-action")

            # exit node choices
            peers = status.get("Peer") or {}
            self._peer_map = {}
            labels = ["None"]
            for peer in peers.values():
                if not peer.get("ExitNodeOption"):
                    continue
                label = peer.get("HostName") or (peer.get("DNSName") or "").split(".")[0]
                if label:
                    self._peer_map[label] = peer.get("TailscaleIPs", [label])[0]
                    labels.append(label)

            current = ["Loading…"]
            changed = (self.model.get_n_items() != len(labels)
                       or any(self.model.get_string(i) != labels[i] for i in range(len(labels))))
            if changed:
                self.model.splice(0, self.model.get_n_items(), labels)
            selected = 0
            if exit_id:
                name = self._name_for_id(exit_id, status)
                if name in labels:
                    selected = labels.index(name)
            # Only touch the selection when it really differs: assigning it
            # rebuilds the combo's dropdown and would close it under the
            # user's cursor while the 4 s poll runs.
            if self.row_node.get_selected() != selected:
                self.row_node.set_selected(selected)
            log("refresh: labels=%s changed=%s selected=%s rows=%d" %
                (labels, changed, selected, self.model.get_n_items()))
            if hasattr(self, "exit_group"):
                self.exit_group.set_description(
                    "Routes all internet traffic through the selected machine. "
                    "(%d exit node%s found)" % (len(labels) - 1,
                                                "" if len(labels) == 2 else "s"))

            allow_lan = bool(prefs.get("ExitNodeAllowLANAccess"))
            self.sw_lan.set_active(allow_lan)
            self.sw_lan.set_sensitive(bool(exit_id))

            operator = (prefs.get("OperatorUser") or "")
            if operator == os.environ.get("USER", ""):
                self.lbl_hint.set_text(
                    "Administrator rights granted for this user (tailscaled operator) — "
                    "changes apply immediately, no password.")
            else:
                self.lbl_hint.set_text(
                    "Each change asks for your password (sudo). The password goes "
                    "straight to sudo via a dialog; this app never sees it.")
        finally:
            self._updating = False

    def _name_for_id(self, stable_id, status=None):
        try:
            if status is None:
                status = localapi("/localapi/v0/status")
        except Exception:  # noqa: BLE001
            return None
        for peer in (status.get("Peer") or {}).values():
            if peer.get("ID") == stable_id:
                return peer.get("HostName") or (peer.get("DNSName") or "").split(".")[0]
        return None


class App(Adw.Application):
    def __init__(self):
        super().__init__(application_id=APP_ID, flags=Gio.ApplicationFlags.DEFAULT_FLAGS)
        self.window = None

    def do_activate(self):
        if not self.window:
            self.window = Window(self)
        else:
            self.window.refresh()
        self.window.present()


def main():
    if "--status" in sys.argv:
        status = localapi("/localapi/v0/status")
        print(status.get("BackendState"))
        return 0
    try:
        open(LOG_PATH, "w").close()
    except OSError:
        pass
    log("start pid=%d" % os.getpid())
    return App().run(sys.argv)


if __name__ == "__main__":
    sys.exit(main())
