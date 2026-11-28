#!/usr/bin/env python3
"""Find / focus an X11 window by its WM_CLASS.

  webapp_win.py find  <class>   print the id of the first visible mapped window
                                whose WM_CLASS class part matches <class> (exit 1)
  webapp_win.py focus <window>  raise + activate that window (EWMH _NET_ACTIVE_WINDOW)

Uses libX11 directly through ctypes, so it needs no extra packages.
"""
import ctypes
import ctypes.util
import sys

xlib = ctypes.CDLL(ctypes.util.find_library("X11"))

Window = ctypes.c_ulong
Atom = ctypes.c_ulong

xlib.XOpenDisplay.restype = ctypes.c_void_p
xlib.XOpenDisplay.argtypes = [ctypes.c_char_p]
xlib.XInternAtom.restype = Atom
xlib.XInternAtom.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_int]
xlib.XDefaultRootWindow.restype = Window
xlib.XDefaultRootWindow.argtypes = [ctypes.c_void_p]
xlib.XQueryTree.argtypes = [ctypes.c_void_p, Window, ctypes.POINTER(Window),
                            ctypes.POINTER(Window), ctypes.POINTER(ctypes.POINTER(Window)),
                            ctypes.POINTER(ctypes.c_uint)]
xlib.XFree.argtypes = [ctypes.c_void_p]
xlib.XGetWindowProperty.restype = ctypes.c_int
xlib.XGetWindowProperty.argtypes = [
    ctypes.c_void_p, Window, Atom, ctypes.c_long, ctypes.c_long, ctypes.c_int,
    Atom, ctypes.POINTER(Atom), ctypes.POINTER(ctypes.c_int),
    ctypes.POINTER(ctypes.c_ulong), ctypes.POINTER(ctypes.c_ulong),
    ctypes.POINTER(ctypes.c_void_p)]


class XWindowAttributes(ctypes.Structure):
    _fields_ = [
        ("x", ctypes.c_int), ("y", ctypes.c_int),
        ("width", ctypes.c_int), ("height", ctypes.c_int),
        ("border_width", ctypes.c_int), ("depth", ctypes.c_int),
        ("visual", ctypes.c_void_p), ("root", Window),
        ("class", ctypes.c_int), ("bit_gravity", ctypes.c_int),
        ("win_gravity", ctypes.c_int), ("backing_store", ctypes.c_int),
        ("backing_planes", ctypes.c_ulong), ("backing_pixel", ctypes.c_ulong),
        ("save_under", ctypes.c_int), ("colormap", ctypes.c_ulong),
        ("map_installed", ctypes.c_int), ("map_state", ctypes.c_int),
        ("all_event_masks", ctypes.c_long), ("your_event_mask", ctypes.c_long),
        ("do_not_propagate_mask", ctypes.c_long), ("override_redirect", ctypes.c_int),
        ("screen", ctypes.c_void_p),
    ]


XGetWindowAttributes = xlib.XGetWindowAttributes
XGetWindowAttributes.argtypes = [ctypes.c_void_p, Window, ctypes.POINTER(XWindowAttributes)]
IsViewable = 2


class XClientMessageEvent(ctypes.Structure):
    _fields_ = [
        ("type", ctypes.c_int), ("serial", ctypes.c_ulong),
        ("send_event", ctypes.c_int), ("display", ctypes.c_void_p),
        ("window", Window), ("message_type", Atom), ("format", ctypes.c_int),
        ("l", ctypes.c_long * 5),
    ]


class XEvent(ctypes.Union):
    _fields_ = [("xclient", XClientMessageEvent), ("pad", ctypes.c_long * 24)]


def wm_class(disp, win):
    """Return (instance, class) for a window, or (None, None)."""
    cls_atom = xlib.XInternAtom(disp, b"WM_CLASS", 0)
    actual_type = Atom()
    actual_format = ctypes.c_int()
    nitems = ctypes.c_ulong()
    bytes_after = ctypes.c_ulong()
    prop = ctypes.c_void_p()
    rc = xlib.XGetWindowProperty(disp, win, cls_atom, 0, 1024, 0, 0,
                                 ctypes.byref(actual_type), ctypes.byref(actual_format),
                                 ctypes.byref(nitems), ctypes.byref(bytes_after),
                                 ctypes.byref(prop))
    if rc != 0 or not prop.value or nitems.value < 2:
        return (None, None)
    raw = ctypes.string_at(prop.value, nitems.value)
    xlib.XFree(prop)
    parts = [p.decode("utf-8", "replace") for p in raw.split(b"\0") if p]
    return (parts[0], parts[1]) if len(parts) >= 2 else (None, None)


def windows(disp, root, depth=0):
    r = Window()
    parent = Window()
    children = ctypes.POINTER(Window)()
    n = ctypes.c_uint()
    if not xlib.XQueryTree(disp, root, ctypes.byref(r), ctypes.byref(parent),
                           ctypes.byref(children), ctypes.byref(n)):
        return []
    out = [children[i] for i in range(n.value)]
    xlib.XFree(children)
    # mutter reparents client windows into frame windows, so look a couple of
    # levels deeper than the root's immediate children
    if depth < 3:
        for win in list(out):
            out.extend(windows(disp, win, depth + 1))
    return out


def cmd_find(name):
    disp = xlib.XOpenDisplay(None)
    if not disp:
        print("cannot open display", file=sys.stderr)
        return 2
    for win in windows(disp, xlib.XDefaultRootWindow(disp)):
        inst, cls = wm_class(disp, win)
        if cls and cls.lower() == name.lower():
            attrs = XWindowAttributes()
            if XGetWindowAttributes(disp, win, ctypes.byref(attrs)):
                if attrs.map_state == IsViewable and attrs.width > 200 and attrs.height > 200:
                    print(hex(win))
                    return 0
    return 1


def cmd_focus(win_id):
    disp = xlib.XOpenDisplay(None)
    if not disp:
        print("cannot open display", file=sys.stderr)
        return 2
    root = xlib.XDefaultRootWindow(disp)
    win = Window(int(win_id, 0))
    ev = XEvent()
    ev.xclient.type = 33  # ClientMessage
    ev.xclient.serial = 0
    ev.xclient.send_event = 1
    ev.xclient.display = disp
    ev.xclient.window = win
    ev.xclient.message_type = xlib.XInternAtom(disp, b"_NET_ACTIVE_WINDOW", 0)
    ev.xclient.format = 32
    ev.xclient.l[0] = 2  # source indication: pager/launcher
    ev.xclient.l[1] = 0  # timestamp: CurrentTime
    ev.xclient.l[2] = 0
    mask = (1 << 20) | (1 << 19)  # SubstructureRedirectMask | SubstructureNotifyMask
    xlib.XSendEvent(disp, root, 0, mask, ctypes.byref(ev))
    # also ask the WM to de-iconify, in case it was minimised
    ev.xclient.message_type = xlib.XInternAtom(disp, b"_NET_ACTIVE_WINDOW", 0)
    xlib.XFlush(disp)
    xlib.XCloseDisplay(disp)
    return 0


if __name__ == "__main__":
    if len(sys.argv) != 3 or sys.argv[1] not in ("find", "focus"):
        print(__doc__, file=sys.stderr)
        sys.exit(2)
    if sys.argv[1] == "find":
        sys.exit(cmd_find(sys.argv[2]))
    sys.exit(cmd_focus(sys.argv[2]))
