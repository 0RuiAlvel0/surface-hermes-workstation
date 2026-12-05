# -1 — Bootstrap: from a laptop to a machine that can be handed over

**Goal:** a booted Ubuntu 24.04 with the repo cloned, a linux-surface kernel where it
applies, and Hermes installed and talking to a model — the state from which an agent can
do the remaining twelve modules on its own.
**Who does this:** a human, by hand. Until step 8 there is no agent on the machine to
delegate to, which is the whole reason this module exists.
**Time:** 60–90 min, most of it download and install time. Two reboots.

Numbering here matches `README.md` §"Setup: the nine steps you do by hand" exactly, so you can
read either one and land in the same place. This file is the long version: it says where you
are standing for each step, and what to do when one goes wrong.

## What you need before you start

| You need | Why | Notes |
|---|---|---|
| The laptop | | x86_64. Surface only for modules 10/80/95 — see step 0 |
| USB stick, 8 GB+ | the installer | **its contents are destroyed** |
| A second device or pen and paper | the LUKS recovery key | photograph it *and* write it; there is no recovery without it |
| A model provider API key | `hermes setup` in step 8 | Nous Portal or any supported provider |
| Network | the installer and `apt` | wired is less exciting than Wi-Fi during an install |
| Optional: Tailscale account | module 60 | |
| Optional: Microsoft account | modules 50 (webapps) and 70 (OneDrive) | |
| GitHub account | **not needed** | the repo is public; cloning needs no credential |
| 60–90 minutes | | do not start this at 1 a.m. before a call |

Back up the old machine first. Step 3 erases a disk.

## Step 0 — Hardware triage (the only place this guide branches)

**Where:** on the new laptop, once Ubuntu is installed. If you are still shopping or
choosing an ISO, this decides what you will get.

```bash
cat /sys/class/dmi/id/product_name
systemd-detect-virt
```

| What it says | What applies | What to expect later |
|---|---|---|
| `Surface Book` / `Surface Pro` / any `Surface` | everything | the reference machine for this repo |
| a Surface, but not a Book 1 | 10 applies (MOK enrolment may differ); 80 and 95 are **model-specific** | run 80 and fix what does not enumerate rather than assuming |
| any other laptop | **skip 10, 80, 95** | no touchscreen stack, no IPU3 camera, no dGPU switch — the gates say so and change nothing |
| `kvm`, `oracle`, `vmware` | skip 10, 80, 95 | no battery, no lid, no webcam worth bridging |

Everything from module 20 on is plain GNOME on Wayland and does not care what the hardware
is: the pointer stack, the trays, the app map, Tailscale, OneDrive. Only the kernel, the
camera and the dGPU/suspend diagnostics are Surface-shaped, and each of those declares
`hardware_gate` in `manifest.json` so the agent cannot accidentally apply them elsewhere.

## Step 1 — Make the installer USB

**Where:** on any computer that already works, in a terminal.

Download Ubuntu 24.04 desktop and check it:

```bash
cd ~/Downloads
BASE=https://releases.ubuntu.com/24.04
curl -LO "$BASE/SHA256SUMS"
curl -LO "$BASE/SHA256SUMS.gpg"
gpg --verify SHA256SUMS.gpg SHA256SUMS     # expect: Good signature from Ubuntu CD Image ...
ISO=$(awk '/desktop-amd64\.iso/ {print $2; exit}' SHA256SUMS)
echo "$ISO"
curl -LO "$BASE/$ISO"
sha256sum -c SHA256SUMS --ignore-missing   # expect: ubuntu-...iso: OK
```

The signature check is the one that matters: a mirror serving you a modified ISO also
serves you a matching checksum file. `gpg --verify` is what breaks that pair.

Then write it to the stick:

```bash
lsblk -o NAME,SIZE,MODEL,TRAN,MOUNTPOINT   # find the stick: TRAN=usb, no mountpoint
sudo dd if="$ISO" of=/dev/sdX bs=4M status=progress oflag=direct conv=fsync
sync
```

`/dev/sdX` is the **whole disk**, not a partition (`/dev/sdb`, never `/dev/sdb1`). Getting
this wrong destroys the disk you named — check `lsblk` twice, then check the size. Any
image writer (GNOME Disks ⋮ → *Restore Disk Image*, balenaEtcher) is equivalent.

## Step 2 — Boot the laptop from the stick

**Where:** with the laptop off and the stick inserted.

- **Surface:** power off. Hold **Volume Down**, tap **Power**, keep holding Volume Down
  until the Surface logo appears, then release. (Or power on holding Volume Down into
  UEFI → *Boot configuration* → boot the USB device.)
- **Everything else:** F12 at the vendor splash screen for the boot menu, or F2/Del into the
  firmware settings and change the boot order.

Two Surface-only notes:

- **Secure Boot** is a real choice, not a checkbox to clear blindly. linux-surface boots
  with it *on* via MOK enrolment — module 10 walks that path. The straightforward route is
  Secure Boot **off**, which is what this machine did, at the cost of weaker TPM PCR 7
  binding (see `runbooks/05-disk-encryption.md`).
- Keep the base/clipboard attached: it carries the keyboard and the battery.

## Step 3 — The installer: encryption (the irreversible screen)

**Where:** the installer, at the **Installation type** screen.

1. Language and keyboard, then network. Connect — the installer uses it to fetch updates.
2. Installation type: **Interactive installation**.
3. **Erase disk and install Ubuntu** → **Advanced features…** → **LVM with encryption**.
   This is module 05 and it is the only chance you get. A dual-boot "install alongside"
   cannot be encrypted by this installer; decide which you want now.
4. **Write the recovery key down.** The installer prints it; photograph it and write it,
   then store both off the machine. Forgetting the passphrase with no key is not a support
   question, it is data loss.

## Step 4 — The installer: everything else, then first boot

**Where:** still in the installer, then on the fresh desktop.

1. Third-party software: leave unticked. There is no NVIDIA driver to install here
   (module 95 explains why) and nothing else in the repo needs it.
2. User account: the username becomes `/home/<name>` and appears in paths throughout this
   repo. Pick something you are happy to see in screenshots. Automatic login: off.
3. Timezone and hostname. Install, reboot, remove the USB.
4. Log in. Expect one LUKS passphrase prompt before the login screen; that is normal.

## Step 5 — Prove it is Wayland

**Where:** the new desktop. Open a terminal — `Ctrl+Alt+T`, or *Terminal* from the app grid.

```bash
echo "$XDG_SESSION_TYPE"        # must print: wayland
```

If it prints `x11`: log out, click the gear icon at the bottom-right of the login screen,
choose **Ubuntu on Wayland**, log back in, run the command again. Everything in modules
40–50 is configured around per-output scaling; on X11 a 3000×2000 panel and an external
monitor cannot both be right. README §"Why Wayland".

## Step 6 — Base packages and the repo

**Where:** that same terminal.

```bash
sudo apt update
sudo apt install -y git curl wget jq build-essential python3-pip gnome-shell-extension-appindicator
# the owner segment of this repo's URL, as it appears in your address bar
git clone "https://github.com/<account>/surface-hermes-workstation" ~/projects/surface-hermes-workstation
cd ~/projects/surface-hermes-workstation
./verify/00-preflight.sh
```

`gnome-shell-extension-appindicator` is not optional — without it the tray icons that
modules 20 and 60 install are invisible, and module 30's whole point is noticing failures.
`verify/00-preflight.sh` should already be green here; red means the install diverged from
a stock 24.04 and is worth reading before continuing.

## Step 7 — Kernel (Surface only)

**Where:** the same terminal, then one reboot.

Run module 10's **Do** section by hand now: add the linux-surface repository, install
`linux-image-surface linux-headers-surface iptsd libwacom-surface surface-control`, reboot,
and confirm `uname -r` contains `-surface`.

You can also skip it and let the agent do it after handover — the type cover is a plain USB
keyboard and works on the stock kernel. Do it by hand only if you need the touchscreen or
pen working *before* the handover, or if the detachable base misbehaves.

On non-Surface hardware: skip. Module 10 is gated and will refuse.

## Step 8 — Hermes

**Where:** the same terminal.

```bash
curl -fsSL https://hermes-agent.nousresearch.com/install.sh | bash
exec "$SHELL" -l          # so ~/.local/bin is on PATH
hermes --version
hermes setup              # provider, model, API key
hermes doctor             # should report a working provider
hermes gateway install    # the background service module 30 observes
cd ~/projects/surface-hermes-workstation
./install.sh --module 20  # session-status plugin, tray scripts, units
```

`hermes setup` writes the key to `~/.hermes/.env` (mode 600) and everything else to
`~/.hermes/config.yaml`. Do not put a key in `config.yaml`, a unit file, or a shell profile.

## Step 9 — Hand over

**Where:** the same terminal, in the repo directory.

```bash
cd ~/projects/surface-hermes-workstation
hermes
```

When the prompt appears, paste this, verbatim, and press Enter:

> Read `AGENT.md` and `manifest.json`. Run `verify/verify-all`. Implement only the modules
> that are not green, in manifest order, one at a time, and stop to report after each.
> Never claim a module is done without its verify output.

Expected first move: `verify/verify-all` prints the table, the agent writes `machine.md`
from the recon in `AGENT.md` §1, then starts at the first red module. On a Surface that
will normally be 10; on anything else, 30.

## Verify

```bash
./verify/-1-bootstrap.sh
```

Green here means: Ubuntu 24.04, Wayland, disk encryption decided (or an advisory you have
accepted), the base packages present, Hermes installed with a configured provider, the
gateway service active, and the session-status plugin in place. From that point the
remaining work is delegated.

## What still needs your hands after the handover

- **Every `sudo` prompt.** `AGENT.md` forbids working around them; stay nearby.
- **Tailscale login** — `tailscale up` prints a URL you must open (module 60).
- **rclone / OneDrive OAuth** — a browser round-trip plus a config password you choose and
  cannot recover; the mount dies without it (module 70).
- **Microsoft logins** behind Word, Excel, OneNote and Gemini (module 50).
- **A reboot** after the kernel lands, and the MOK blue screen if Secure Boot stayed on.

## Rollback

Reinstall. Encryption is one-way, and there is nothing else here to undo.

## Notes

- Expect at least one LUKS passphrase prompt before the login screen, and a second after a
  firmware update. That is normal.
- On non-Surface hardware the agent will report modules 10/80/95 as *skipped, gated* — that
  is the design working, not a failure to install something.
- Surface Book 1 specifically: lid close is plain `s2idle` and the session survives it.
  Hibernation is the fragile part — one per cold boot, on demand, never wired to the lid
  (module 95).

---

[All modules](../docs/README.md) · [00 · Preflight →](00-preflight.md)
<!-- module-nav -->
