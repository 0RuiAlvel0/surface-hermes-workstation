# A Surface Book, Linux, and an agent that lives in the machine

**The guide, in order:** [`docs/README.md`](docs/README.md) — all thirteen runbooks, grouped
by phase, with what each one does, how long it takes, and a by-symptom index. This page is
the story; that one is the map.

This is written on a 2015 Microsoft Surface Book — Core i7-6600U, 16 GB, a 3000×2000 panel,
with a Dell P2421D 2560×1440 on a Surface Dock — running Ubuntu 24.04 with a kernel Microsoft
never shipped. I do not open applications from a launcher: I press `Super+Enter`, an agent
appears in a terminal, and I tell it what I want, which is what I am doing right now, in the
machine being described.

I also do not use the mouse much, but not because I beat it. Keyboard scrolling is solved and
I have not missed a wheel. Keyboard *clicking* is about seventy percent there: it works on
sparse pages and fails on dense ones. That distinction runs through this whole document, and
the open items are tracked in [`docs/BUGS.md`](docs/BUGS.md) rather than smoothed over.

The point of this document is not "look at my dotfiles". It is that the whole thing can be
rebuilt, in order, on another laptop, by an agent that reads this repository and follows it.
That constraint shaped every decision below: if a step cannot be verified by a command, it
does not belong in the guide.

Everything is in one repo: the prose you are reading, the scripts, the systemd units, and a
per-module check that answers "is this actually done?" You can read it as a tutorial, or you
can hand it to an agent and walk away.

It also starts earlier than you would expect. The first runbook is not a module on a finished
machine — it is the hour you spend with a USB stick, because nothing can be delegated to a
machine that does not exist yet.

> **Starting from a bare laptop?** Everything below describes the finished machine. The path
> to it is [Setup: the nine steps you do by hand](#setup-the-nine-steps-you-do-by-hand).
> Start there.

---

## What the machine does now

| I press | What happens |
|---|---|
| `Super+Enter` | Guake drops down with the agent already running in it |
| `Ctrl+Enter` | label the clickable targets it can find; type a label to click it — **partial**, see [BUG-001](docs/BUGS.md#bug-001) |
| `Shift+Enter` / `Alt+Enter` | the same, for double-click / right-click |
| `Ctrl+Shift+Enter` | a 6×6 grid; one label moves the pointer and starts keyboard scrolling — **this one works** |
| `Super+X` | x.com, as its own window |
| `Super+V` | VS Code — raised if open, launched if not |
| `Super+W` / `E` / `O` / `G` | Word, Excel, OneNote, Gemini, each as an app window |
| `Super+T` | a small Tailscale panel: connect, disconnect, pick an exit node |
| `Super+C` | the camera on or off (privacy switch, not a launcher) |
| — | `~/OneDrive` is a real folder, files on demand |

That is the whole interface. One letter per app, one chord for the agent, and three chords
for the pointer — of which the scrolling one earns its keep every day and the clicking ones
are still being worked on.

---

## Why this hardware needs a special kernel

A Surface Book boots stock Ubuntu and then gets most of the machine wrong. The touchscreen
and pen do nothing, because they are not a plain HID digitizer — they sit behind Intel's
precision-touch stack. The detachable base is a mystery to the kernel. Battery reporting is
half there. The type cover's special keys are dead.

`linux-surface` is a small patch set on top of mainline that adds those drivers, packaged as
a normal kernel package for normal Ubuntu. It is not a distribution: same Ubuntu, different
kernel. On this machine that means `7.2.13-1-surface`, GNOME 46, Wayland.

The install is twenty minutes and one reboot. The part worth writing down is that the
control CLI is called `surface`, not `surface-control`, which is the kind of detail that
makes a hand-written guide differ from a generated one.

→ [`runbooks/10-base-os.md`](runbooks/10-base-os.md)

## Why Wayland, specifically

Not ideology. Scaling. This machine has a 3000×2000 internal panel that wants 2× and a Dell
P2421D external that wants 1×. X11 cannot do that: one global scale factor, so one of the two
screens is either unusable tiny or unusably large. Wayland's per-output scaling is the
reason this is a usable workstation.

That decision costs something, and it costs it in exactly the tools I care about. X11 has
`xdotool` and a global coordinate space; Wayland does not. Every keyboard-pointer tool below
is shaped by that: accessibility APIs report *logical* coordinates while the compositor draws
in *device* pixels, and a naive overlay lands in the top-left quadrant of a HiDPI screen.

→ [`runbooks/00-preflight.md`](runbooks/00-preflight.md)

## The agent lives in the machine

Hermes Agent runs as a user service on this box. It has the machine's tools — files, terminal,
browser — and it persists between sessions, so "the thing that set this up" and "the thing I
ask questions of" is the same process.

The interface is Guake, a drop-down terminal, bound to `Super+Enter`. That sounds trivial and
it is the most-used thing on the machine: it appears over whatever is running, keeps its
scrollback, and disappears. No window management, no launcher.

There is a trap in making that automatic. Guake runs its startup script as a **detached
subprocess with stdin/stdout/stderr closed**, so `exec hermes --tui` dies instantly and shows
up as `<defunct>`. The hook waits for Guake's D-Bus remote control and asks Guake to type the
command into a tab, so the TUI gets a real TTY. It also uses the absolute path to the binary,
because Guake's environment does not include `~/.local/bin`.

One annoyance I have not solved: **copy and paste inside Guake is unreliable.** Guake binds
copy/paste to `Ctrl+Shift+C` / `Ctrl+Shift+V` as in-window GTK accelerators, and nothing here
shadows them, yet pasting into the TUI sometimes does nothing and sometimes drops the first
line. `wl-copy` / `wl-paste` work fine, so the compositor clipboard is healthy; the fault is
in the terminal/TUI path. It is [BUG-003](docs/BUGS.md#bug-003), with the experiments written
down.

→ [`runbooks/20-hermes.md`](runbooks/20-hermes.md), [`runbooks/30-guake-session-tray.md`](runbooks/30-guake-session-tray.md)

## The mouse is mostly optional

This is the part I wanted most, and the part where the honest score is about seventy percent.

**Scrolling is solved.** `Ctrl+Shift+Enter` lays a 6×6 grid over the screen; one label moves
the pointer into a cell and hands over to scroll mode, where `w/a/s/d` scroll whatever is
underneath in wheel-sized steps, hold to keep going. `Ctrl+Super+Enter` comes back to the same
spot later. I have not reached for a scroll wheel since this started working, and it is the
feature I would miss first.

**Clicking half-works.** neru labels clickable targets — links, buttons, menu items, the GNOME
top bar, tray icons — and you click by typing the label. Three chords, one per mouse action,
three keys maximum each:

```
Ctrl+Enter   click
Shift+Enter  double-click
Alt+Enter    right-click
```

The chord *is* the action. No mode, no "now choose a button". The constraint was explicit from
the start: I do not have enough fingers for four-key chords, and I am not going to remember
which mode I am in.

Where it falls short, today — and this is why the mouse still exists on this machine:

- **Many targets I want are never labelled.** Custom canvas UIs, parts of some web apps, and
  chunks of the GNOME shell expose nothing the accessibility API can see. No label, no click.
- **On dense screens the labels pile up.** Two or three hints land on top of each other and
  the characters you need to type are hidden underneath the others, so you cannot read the
  label you are supposed to type.
- **The label alphabet is fixed** (`1-9`, `qwerty…`), so a screen with forty targets runs out
  of short codes and the hints get longer and more crowded rather than smarter.

That is the current state, measured rather than hoped for. Keyboard clicking is the goal;
the mouse is still the fallback for dense UI. Both gaps are [BUG-001](docs/BUGS.md#bug-001) and
[BUG-002](docs/BUGS.md#bug-002), with what has been tried so far.

Three things had to be solved, and each one is a paragraph of config:

**Hints land in the wrong place on HiDPI.** AT-SPI reports logical, window-relative extents;
the overlay is drawn in device pixels on a 3000×2000 panel at 2×. The labels go to the
top-left quadrant. Fix: contour (pixel) detection, which yields device-space coordinates.

**Scrolling is not clicking.** The tool I wanted to replace on Windows, DesktopScroll, works
like this: pick a spot, then scroll it. So `Ctrl+Shift+Enter` opens a 6×6 grid, one label
puts the pointer in that cell *and* hands over to scroll mode, and `w/a/s/d` scroll what is
under the pointer. `Ctrl+Super+Enter` returns to the same spot later — long pages should not
cost you the trip back.

**Fine adjustment has to happen inside the flow.** You only discover a hint is 20 px off after
committing to it. A separate "nudge mode" you must remember to enter beforehand is useless;
where nudging exists, it lives in the same interaction.

One more thing nobody tells you: neru's evdev proxy **swallows** a matched chord — the
application never sees it. So a neru binding on `Ctrl+Shift+C` silently breaks terminal copy.
Every non-mouse chord here uses `Ctrl+Alt+…` on purpose.

→ [`runbooks/40-keyboard-mouse.md`](runbooks/40-keyboard-mouse.md)

## One key per app

`Super+<letter>` brings an app up. The important word is *brings*: if it is already open, the
existing window is raised, not a second copy launched. That is a three-line shell script
(`focus-or-run <wm-class> <command>`) and it changes how the desktop feels — pressing the
key is idempotent, so you press it without thinking.

Web apps get their own chromeless window: `Super+W` is Word, `Super+X` is x.com. The trick is
a stable `WM_CLASS` and a `.desktop` file whose `StartupWMClass` matches, otherwise the thing
you rail about is "why do I have six Word windows".

→ [`runbooks/50-shortcuts-webapps.md`](runbooks/50-shortcuts-webapps.md)

## The network and the cloud

**Tailscale** connects this machine to the rest of my devices. The daily problem was that
every state change needs root, so a toggle meant `sudo tailscale …` in a terminal I had to
summon first. Fix, in order of importance: give my user operator rights
(`sudo tailscale set --operator=$USER`), and for everything else a small GTK panel bound to
`Super+T` that tries unprivileged first and re-runs through `sudo -A` with a zenity askpass
helper — the password goes from zenity to sudo, never through the panel process.

There is also a diagnostic I did not expect to need: `ts-path-check`. Some networks open TCP
443 and then drop the TLS handshake for `controlplane.tailscale.com` specifically. That looks
exactly like "Tailscale is broken", costs an hour of reinstalling, and is nothing to do with
your machine.

**OneDrive** is a real folder at `~/OneDrive`, on demand, through an rclone VFS mount. Files
materialise when opened and are cached (20 GB cap). Two details make it livable: the cache is
in `full` mode, because apps that rewrite a file in place break the faster modes; and the
systemd unit has `StartLimitIntervalSec=0` with `Restart=always`, because at login the keyring
may still be locked and the first mount fails with *"couldn't decrypt"*. Without that, systemd
gives up and the folder never appears.

The security part matters more than the convenience: the OAuth token grants access to the
whole drive, so the rclone config is encrypted at rest and its password lives in the login
keyring, never in a unit file or shell history.

→ [`runbooks/60-tailscale.md`](runbooks/60-tailscale.md), [`runbooks/70-onedrive.md`](runbooks/70-onedrive.md)

## An indicator for the things that break

This setup has a lot of moving parts, and most failures are silent: a camera bridge dies, the
agent is waiting on an answer, a process crashed three days ago. So there is a tray icon that
says which:

- **spinning** — the agent is working
- **red** — it needs attention (fed by a plugin hook, not by guessing)
- **grey** — idle, still visible
- **error** — the background service is down

and a second icon for crashes: red `!` when there are unreviewed crash reports spooled from
`/var/crash`, green check when clean. That is how the suspend bug below was finally pinned
down — the crash report showed up in the tray before it showed up in my head.

Two things this taught me about tray icons on GNOME: registering a well-known bus name makes
appindicator's scanner and your own registration disagree and you get two identical icons
(use `conn.get_unique_name()`); and on Yaru, `emblem-ok` and `emblem-checkmark` do not resolve,
while `emblem-default` does. Both are the kind of thing you fix once and document.

→ [`runbooks/30-guake-session-tray.md`](runbooks/30-guake-session-tray.md)

## Bugs, not just limits

Two files, two jobs. [`docs/KNOWN-LIMITS.md`](docs/KNOWN-LIMITS.md) is what the hardware will
not do — the ceiling, measured. [`docs/BUGS.md`](docs/BUGS.md) is what my software should do
and currently does not: nine numbered entries, each with a status, the command that shows the
problem, what has been tried, and the cheapest next experiment.

The two that matter most are the ones I would have been tempted to leave out:

- **BUG-001 / BUG-002 — keyboard clicking.** Labels miss whole classes of targets, and on
  dense screens they overlap until you cannot read the characters you are meant to type.
  Scrolling is solved; clicking is not, and the mouse is still on the desk because of it.
- **BUG-003 — copy/paste in Guake.** Unreliable in both directions, with three causes already
  ruled out and three tests queued.

Keeping a numbered list instead of editing the prose is deliberate: a document that is only
rewritten in place always ends up describing whatever happens to work today. A list with a
status column makes progress and regress visible in `git log`, and gives the next agent
something to close rather than something to reinterpret.

## What does not work

A setup guide that ends with "everything works" is lying, and the lies are where other
people's weekends go. Four things are broken or capped on this machine — the detail is in
[`docs/KNOWN-LIMITS.md`](docs/KNOWN-LIMITS.md), the numbering in
[`docs/BUGS.md`](docs/BUGS.md).

**The camera is 720p and flat.** The sensors are raw Bayer behind Intel's IPU3, and
libcamera ships no calibration file for them — so the ISP runs with no tone curves, no AWB
matrices, no denoise. Windows looks better because Intel's Windows ISP has all of it. Capped
at 720p regardless of sensor resolution. The fix is a `gamma=1.6` + saturation chain, and the
bigger fix is lighting your face instead of the wall. ~22% of one core at 720p30, which is
why it runs only while in use, on `Super+C`.

**Bluetooth calls are silent.** HFP capture works; HFP playback does not — `corrupted SCO
packet` in the journal, clustered around the A2DP ↔ HFP switch. The headset is A2DP-only, the
microphone is the built-in one, and selecting the headset mic is the trap that looks like
"Meet has no audio".

**The discrete GPU does not exist.** `lspci` shows one GPU, the Intel one. The base is
attached (two batteries) and the power switch node exists, but nothing claims the device — no
`nouveau` loaded, no NVIDIA driver — so the firmware never closes the switch and the card is
invisible. There is a probe script that forces the switch and re-scans; the result tells you
whether the attached base even has a GPU. On this one, it does not.

**Hibernation is not dependable.** Sleep itself is fine now: the kernel enters `s2idle`, the
session survives, and you come back exactly where you were — for about 2–4 %/h of drain. What
does not work is what I actually wanted: close the lid, let it sleep, have it hibernate later.
The RTC alarm wakes it on schedule, the hibernate step fails, and it goes back to sleeping, every
cycle. Hibernation *can* work here — a real image, a real power-off, the session restored — but
only as the first sleep after a cold boot, on demand, with `HibernateMode=shutdown` and `iptsd`
stopped first. So the lid stays on plain suspend and I use `systemctl hibernate` when I want the
machine cold.

I would rather publish these four paragraphs than a fifth tip about speeding up boot.

→ [`docs/KNOWN-LIMITS.md`](docs/KNOWN-LIMITS.md)

## The one thing I would do differently

Encrypt the disk at install time. This machine is plain ext4 with Secure Boot off and a TPM
sitting unused — the single gap in an otherwise deliberate setup. And it cannot be fixed now:
encrypting a live root filesystem is not a thing, so it is a reinstall.

So it is module **05**, before the kernel, before anything. And the guide says the quiet part
out loud: TPM-only unlock protects the disk, not the machine. It stops someone pulling the
drive; it does not stop someone booting your laptop with a modified bootloader, because they
get the same key release you do. If that matters, add a PIN.

→ [`runbooks/05-disk-encryption.md`](runbooks/05-disk-encryption.md)

## Setup: the nine steps you do by hand

Nothing in this repo can run until there is a machine to run it on, so hour zero is yours. Nine
steps, in order, 60–90 minutes of mostly waiting. Where a step happens inside the Ubuntu
installer, I name the screen; where it happens in a terminal, the command is there to copy.

**You need:** the laptop, an 8 GB USB stick (its contents are destroyed), a second device or
paper for the recovery key, and a model provider API key. A GitHub account is *not* needed —
the repo is public.

**1. Make the installer USB.** On a computer that already works, download Ubuntu 24.04 desktop
and check it:

```bash
BASE=https://releases.ubuntu.com/24.04
curl -LO "$BASE/SHA256SUMS" && curl -LO "$BASE/SHA256SUMS.gpg"
ISO=$(awk '/desktop-amd64\.iso/ {print $2; exit}' SHA256SUMS)
curl -LO "$BASE/$ISO" && sha256sum -c SHA256SUMS --ignore-missing
```

Then write it to the stick — GNOME Disks (⋮ → *Restore Disk Image*), balenaEtcher, or
`sudo dd if="$ISO" of=/dev/sdX bs=4M status=progress conv=fsync`, where `/dev/sdX` is the
whole stick (`lsblk` lists it with `TRAN=usb`).

**2. Boot the laptop from the stick.** Restart and pick the USB entry from the boot menu —
F12, F2 or Del on most machines. On a Surface: hold **Volume Down**, tap **Power**, and keep
holding Volume Down until the logo appears.

**3. On the installer's "Installation type" screen, choose Erase disk → Advanced features… →
LVM with encryption.** Then the installer shows a recovery key: photograph it and write it
down, stored off the machine. This is the only step in the whole guide that cannot be redone
afterwards.

**4. Finish the installer** — user account, hostname, timezone, nothing ticked under
third-party software — **reboot, and remove the stick.** Log in.

**5. Open a terminal and confirm Wayland.** Press `Ctrl+Alt+T` (or open *Terminal* from the
app grid) and run:

```bash
echo "$XDG_SESSION_TYPE"
```

`wayland` means you are done with this step. If it prints `x11`: log out, click the gear icon
at the bottom-right of the login screen, choose **Ubuntu on Wayland**, log back in, and run
the command again. Modules 40–50 are built on per-output scaling, which X11 cannot do.

**6. Install the base packages and clone the repo.** Same terminal:

```bash
sudo apt update
sudo apt install -y git curl wget jq build-essential python3-pip gnome-shell-extension-appindicator
git clone "https://github.com/<account>/surface-hermes-workstation" ~/projects/surface-hermes-workstation
cd ~/projects/surface-hermes-workstation && ./verify/00-preflight.sh
```

Replace `<account>` with the owner segment of this repo's URL. The appindicator package is the
one that matters: without it the tray icons modules 20 and 30 install are drawn nowhere.

**7. On a Surface only: the kernel, now or later.** If you want touch and pen working before
the handover, run module 10's *Do* section now — four commands and one reboot, in
[`runbooks/10-base-os.md`](runbooks/10-base-os.md). If you only need to type, skip it: the type
cover works on the stock kernel, and the agent will install it for you. On any other laptop
there is nothing to do — the module is gated off.

**8. Install Hermes and give it a model.** Same terminal:

```bash
curl -fsSL https://hermes-agent.nousresearch.com/install.sh | bash
exec "$SHELL" -l
hermes setup              # asks for provider, model, API key; key goes to ~/.hermes/.env
hermes gateway install
cd ~/projects/surface-hermes-workstation && ./install.sh --module 20
```

`hermes doctor` should agree a provider works before you go on.

**9. Hand over.** In the repo directory:

```bash
hermes
```

When the prompt appears, paste this and press Enter:

> Read `AGENT.md` and `manifest.json`. Run `verify/verify-all`. Implement only the modules
> that are not green, in manifest order, one at a time, and stop to report after each.
> Never claim a module is done without its verify output.

It prints a table of thirteen checks, writes `machine.md` from the machine's own answers, then
works the red ones in order. Stay within reach for `sudo` prompts and the one reboot.

That is the whole handover. The long form — signature verification, MOK enrolment, the
recovery-key caveats, what to do when a step goes wrong — is
[`runbooks/-1-bootstrap.md`](runbooks/-1-bootstrap.md).

### What changes on other hardware

This is the only place the guide forks, and it forks once. Three modules are written against
one specific machine — the linux-surface kernel, the IPU3 camera, the dGPU and suspend
diagnostics — and each declares a `hardware_gate` in the manifest, so an agent cannot apply
them to a ThinkPad and report success.

| Machine | What applies | What you lose |
|---|---|---|
| Surface Book 1 (this one) | everything | nothing |
| another Surface | 10, and possibly 80 and 95 | calibration and the dGPU switch are model-specific — fix what does not enumerate |
| any other laptop | 00–70 and 90 | touch, pen, IPU3 camera, dGPU, the lid-close bug — all gated off, and reported as skipped |
| a desktop or VM | 00, 20–70 | no battery, no lid, no camera worth bridging |

Everything from module 20 down is plain GNOME on Wayland and does not care what the hardware
is: the pointer stack, the session and crash trays, the app map, Tailscale, OneDrive. That is
the largest part of the setup and all of it transfers.

## Rebuilding it: hand the repo to an agent

The repository is built so an agent can execute it without you reading anything first.

```
README.md          this post
AGENT.md           the operating manual: recon, the loop, reporting, safety rules
manifest.json      module order, hardware gates, verify command per module
runbooks/          exact steps per module, each with detect / do / verify / rollback;
                   `-1-bootstrap` is the human-only hour zero, before any agent exists
scripts/           the actual artifacts, symlinked into ~/.local/bin
systemd/           user units
config/            neru, webapps, the session-status plugin, rclone template, keybindings
verify/            one check per module + verify-all
tools/             audit.sh — identifier scan behind `make audit`
docs/              README.md (the map) + KNOWN-LIMITS.md (the ceiling) + BUGS.md (open list)
```

Two design rules make it work:

**Commands live in runbooks and scripts, never in prose.** Prose explains why; runbooks
execute what. That is what stops the guide rotting when a command changes — and it is why the
README does not contain a single install command.

**Every module can prove it is done.** `verify/verify-all.sh` runs thirteen checks and prints a
PASS/FAIL table. A verify is not "the command exited 0" — a `systemctl enable --now` on a unit
that then crash-loops exits 0 and is the most common false pass in this genre.

So the prompt is one paragraph:

> Read `AGENT.md` and `manifest.json`. Run `verify/verify-all`. Implement only the modules
> that are not green, in manifest order, one at a time, and stop to report after each. Never
> claim a module is done without its verify output.

And the agent gets rules that are not negotiable: never batch modules, never skip a verify,
never invent output, and never work around a sudo prompt. Hardware-gated modules (the Surface
kernel, the camera, the dGPU) refuse to run on hardware that is not a Surface, and say so —
which is the difference between a guide and a thing that breaks someone's ThinkPad while
claiming success.

The machine is named on purpose — the whole point is that this specific 2015 Surface Book
runs this specific stack, and "a laptop" would make the kernel section meaningless. What gets
stripped is account-level identity, not hardware.

The same repo goes public, redacted — and not by hand. `make audit` scans the working tree
*and* the git history in two layers: structural rules that name no one (absolute home paths,
tailnet suffixes, `100.64/10` addresses, MACs, token shapes, key material, long hex), plus a
git-ignored `.forbidden-words` file holding your account name, real name, email and device part
numbers. The rules live in the script; your identifiers live only on your disk. It runs as a
pre-commit hook too, so a leak cannot be introduced by a later commit, only by removing the
hook. `make scan` then runs two independent secret scanners over the same history — gitleaks
(rule-based, with one narrow allowlist for neru's high-entropy grid alphabet) and trufflehog
(entropy- and verification-based) — because agreeing tools disagree usefully. The blog post is
this file. The HTML for the blog is generated from the Markdown, so there is one source of
truth and no second copy to drift.

---

## Why bother

I could have installed Windows and been done in an hour. But then the custom software is
somebody else's, the failures are opaque, and my hands are on the mouse half the day.

What is here instead: a decade-old Microsoft laptop running a community kernel, with every
keyboard action reachable in three keys, an agent on `Super+Enter` that can actually fix
things, and a repository that turns all of it into a repeatable install. The parts that do not
work are written down with numbers attached, because those are the parts you cannot find
anywhere else.
