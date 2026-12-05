# 00 — Preflight

**Goal:** know exactly what machine you are standing on, and write it down.
**Time:** 15 min. **Changes nothing.**

Everything later assumes these facts. Ten minutes here saves an afternoon in module 80,
where "the camera doesn't work" turns out to mean "this is not a Surface at all".

## Detect

```bash
./verify/00-preflight.sh
```

## Do

1. **Record the machine.** Create `machine.md` at the repo root (it is git-ignored):

```bash
{
  echo "# $(date -I) — $(cat /sys/class/dmi/id/product_name)"
  echo
  echo "- distro: $(. /etc/os-release; echo "$PRETTY_NAME")"
  echo "- kernel: $(uname -r)"
  echo "- session: ${XDG_SESSION_TYPE:-unknown} / $(gnome-shell --version)"
  echo "- gpu(pci): $(lspci -nn | grep -Ei 'vga|3d' | tr '\n' ' ')"
  echo "- root: $(findmnt -no SOURCE,FSTYPE /)"
  echo "- encrypted: $(lsblk -o FSTYPE -n | grep -q crypto_LUKS && echo yes || echo no)"
  echo "- tpm: $(ls /sys/class/tpm 2>/dev/null | tr '\n' ' ')"
  echo "- secureboot: $(mokutil --sb-state 2>/dev/null | head -1)"
  echo "- dgpu: $(surface dgpu id 2>&1 | head -1)"
} > machine.md
cat machine.md
```

2. **Confirm the session is Wayland.**

```bash
echo "$XDG_SESSION_TYPE"     # must print: wayland
```

If it prints `x11`: stop and read README §"Why Wayland". Wayland was chosen because X11
forces one global scale factor across all outputs — on a 3000×2000 internal panel at 2×
next to a 2560×1440 external at 1×, X11 makes one of the two unusable. Every keyboard
tool in this repo is configured around that decision.

3. **Install the base tooling.**

```bash
sudo apt update
sudo apt install -y git curl wget jq build-essential python3-pip gnome-shell-extension-appindicator
```

`gnome-shell-extension-appindicator` is not optional: it is what makes StatusNotifierItem
tray icons appear at all. Without it, modules 20 and 60 install services you cannot see.

4. **Set identity and timezone.**

```bash
sudo hostnamectl set-hostname <name>
timedatectl set-timezone <Area/City>
```

5. **Decide module 05 now.** Do not skip past it — it cannot be done later.

## Verify

```bash
./verify/00-preflight.sh   # all ok, or advisories you understand
cat machine.md
```

## Rollback

None needed; this module only writes `machine.md`.

## Why

The single most expensive failure mode in a guide like this is *silent inapplicability*:
running a Surface-specific fix on a ThinkPad, or a PipeWire fix on a PulseAudio box.
The recon table in `AGENT.md` §1 exists to make the agent say "this does not apply here"
instead of inventing a plausible result.

---

[← -1 · Bootstrap](-1-bootstrap.md) · [All modules](../docs/README.md) · [05 · Disk encryption →](05-disk-encryption.md)
<!-- module-nav -->
