# 10 — linux-surface kernel and Surface daemons

**Goal:** replace the stock Ubuntu kernel with one that knows what a Surface is, and get
touch, pen, and hardware control working.
**Applies to:** Surface devices only. **Time:** 25 min + reboot.

## Why a fork is needed

A stock Ubuntu kernel boots on a Surface Book and then gets most of the machine wrong:
the touchscreen and pen do nothing (IPU3/IPTs, not a plain HID digitizer), the detachable
base is a mystery, battery reporting is partial, and the type cover's special keys are
dead. `linux-surface` is a small patch set on top of mainline that adds those drivers.
It is not a distribution — it is the same Ubuntu, with a different kernel package.

## Preconditions

```bash
grep -qi surface /sys/class/dmi/id/product_name && echo "Surface: proceed" || echo "not a Surface: skip this module"
. /etc/os-release && echo "$VERSION_ID"     # 24.04
```

## Detect

```bash
uname -r                       # does it contain "-surface"?
dpkg -l linux-image-surface 2>/dev/null | grep '^ii'
systemctl is-active iptsd@dev-hidraw2.service
```

All three good → skip to module 20.

## Do

1. **Add the repository.** The URLs and key change over time; the authoritative steps are
   at <https://github.com/linux-surface/linux-surface/wiki/Installation-and-Setup>. The
   shape of it:

```bash
wget -qO - https://raw.githubusercontent.com/linux-surface/linux-surface/master/pkg/keys/surface.asc \
  | gpg --dearmor | sudo tee /etc/apt/trusted.gpg.d/linux-surface.gpg >/dev/null
echo "deb [arch=amd64] https://pkg.surfacelinux.com/debian release main" \
  | sudo tee /etc/apt/sources.list.d/linux-surface.list
sudo apt update
```

2. **Install kernel, headers, touch daemon, and the wacom database.**

```bash
sudo apt install -y linux-image-surface linux-headers-surface iptsd libwacom-surface
```

`iptsd` is what makes the touchscreen and pen work. `libwacom-surface` is what stops the
pen being detected as a generic tablet with the wrong button mapping.

3. **Secure Boot?** If it is enabled, enrol the MOK key before rebooting:
   `sudo mokutil --import /var/lib/shim-signed/mok/MOK.der`, then set a one-time password
   and complete enrolment in the blue MOK screen at the next boot. If Secure Boot is off
   (recorded in `machine.md`), nothing to do.

4. **Install the hardware control CLI.**

```bash
sudo apt install -y surface-control
```

The binary is called `surface`, not `surface-control` — `surface status`, `surface dgpu id`,
`surface profile`. This trips up verify scripts written from the package name.

5. **Reboot, and boot the new kernel.**

```bash
sudo reboot
uname -r      # must contain -surface
```

If GRUB still picks the generic kernel, check `dpkg -l | grep linux-image` for a stale
meta-package pinning it, or select the entry once from the GRUB menu.

## Verify

```bash
./verify/10-base-os.sh
```

Expect: kernel `*-surface`, `iptsd` running, `surface` present. Advisories are normal:
`surface-dtx-daemon` fails with *"Failed to access DTX device"* on a Book 1 because the
DTX node it wants is a Book 2+ concept. It is noise in the journal, not a fault.

If the installed `linux-image-surface` version is newer than `uname -r`, the verify script
tells you to reboot — kernels only take effect on boot.

## Rollback

```bash
sudo apt install linux-image-generic
# pick the generic kernel once from GRUB, then remove the surface packages
```

Keep the generic kernel installed until you are sure: it is the way back if the surface
kernel does not boot.

## Notes

- Kernel updates arrive through normal `apt upgrade`. Record the version in `machine.md`
  after each upgrade — "works on 7.2.13-1-surface" is a useful sentence; "works on the
  latest" is not.
- Touch and pen: if `iptsd` fails to start, check `journalctl -u iptsd@dev-hidraw2` — a
  stale instance can hold the hidraw device after a rough shutdown.
- Do **not** install NVIDIA drivers here. See module 95: on this machine there is no
  enumerated GPU to drive.

---

[← 05 · Disk encryption](05-disk-encryption.md) · [All modules](../docs/README.md) · [20 · Hermes →](20-hermes.md)
<!-- module-nav -->
