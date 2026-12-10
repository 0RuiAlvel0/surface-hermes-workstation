# The guide, in order

`README.md` at the repo root is the story: why this machine is set up the way it is.
This page is the map — all thirteen runbooks in the order they run, what each one does,
how long it takes, and the two files that track what is still broken.

Each runbook opens with **Goal**, **Time** and **Preconditions**, and ends with
**Verify** and **Rollback**. Every module has a script in `verify/` that decides whether
it is actually done, so "I ran the steps" is never the same claim as "it works".

## Three ways to use this repo

- **Read it.** [`../README.md`](../README.md) — the long-form account and the reasoning.
- **Rebuild it.** The runbooks below, in order. Each one assumes the previous is green.
- **Fix one thing.** Skip to [By symptom](#by-symptom) instead of reading in sequence.

Starting from a bare laptop? Read [`../runbooks/-1-bootstrap.md`](../runbooks/-1-bootstrap.md)
first. It is hour zero: the part that happens before an agent exists on the machine.

---

## Before there is a machine (human only)

Nothing here can be delegated, because there is no agent on a laptop that has not been
installed yet.

| # | Runbook | What it does | Time |
|---|---|---|---|
| -1 | [Bootstrap](../runbooks/-1-bootstrap.md) | Installer USB and its checksum, the disk-encryption decision, first boot, Hermes install. **Destructive.** Two reboots. | 60–90 min |

## The base system

| # | Runbook | What it does | Time |
|---|---|---|---|
| 00 | [Preflight](../runbooks/00-preflight.md) | Identify the machine and write it down: distro, kernel, session, GPUs, encryption, TPM, Secure Boot. Changes nothing. | 15 min |
| 05 | [Disk encryption](../runbooks/05-disk-encryption.md) | Decide, once, whether this disk is readable by whoever picks it up. LUKS with optional TPM2 unlock. **Installer-time only.** | 30 min |
| 10 | [linux-surface kernel](../runbooks/10-base-os.md) | The community kernel that knows what a Surface is, plus `iptsd` for touch and pen and the `surface` control CLI. | 25 min |

## The agent and the desktop

| # | Runbook | What it does | Time |
|---|---|---|---|
| 20 | [Hermes Agent](../runbooks/20-hermes.md) | Install the agent, run it as a user service that survives reboot, and ship the session-status plugin. | 20 min |
| 30 | [Guake, session tray, crash tray](../runbooks/30-guake-session-tray.md) | One chord from anywhere to a terminal with the agent in it, plus the two tray icons and the watchdog that keeps them alive. | 25 min |
| 40 | [Driving the mouse from the keyboard](../runbooks/40-keyboard-mouse.md) | neru hints, the 6×6 grid, keyboard scrolling, and the three chords that map to click / double-click / right-click. | 30 min |
| 50 | [One key per app](../runbooks/50-shortcuts-webapps.md) | The `Super+<letter>` map, web apps in their own windows, and `focus-or-run` so a second press raises instead of relaunching. | 20 min |

## Network, cloud, and hardware

| # | Runbook | What it does | Time |
|---|---|---|---|
| 60 | [Tailscale](../runbooks/60-tailscale.md) | Join the tailnet, operate it without sudo, and get a GTK panel on `Super+T`. Includes the TLS-handshake diagnostic for "Tailscale is broken" that is really the network. | 20 min |
| 70 | [OneDrive](../runbooks/70-onedrive.md) | `~/OneDrive` as an on-demand rclone VFS mount, with the config encrypted at rest and the key in the login keyring. | 30 min |
| 80 | [Camera](../runbooks/80-camera.md) | IPU3 sensors through libcamera into `v4l2loopback`, 720p, running only while in use. On `Super+C`. | 40 min |
| 90 | [Bluetooth audio](../runbooks/90-bluetooth-audio.md) | A2DP playback that holds, the microphone arrangement that works on calls, and why HFP playback does not. | 15 min |
| 95 | [dGPU, sleep and hibernate](../runbooks/95-dgpu-sleep.md) | The failures that are diagnosed rather than fixed: the GPU that never enumerates, and hibernation that only works once per cold boot. Also the sleep settings that do work, and the type-cover trap that eats an afternoon. | 25 min |

## What is actually broken

Two files, two jobs. Neither is prose you read once.

- [`BUGS.md`](BUGS.md) — what this software *should* do and currently does not. Numbered,
  with a status, the command that shows the problem, what has been tried, and the cheapest
  next experiment.
- [`KNOWN-LIMITS.md`](KNOWN-LIMITS.md) — what the hardware will not do. The ceiling,
  measured, so nobody spends a weekend re-discovering it.

## By symptom

| If this is happening | Read |
|---|---|
| Touch or pen does nothing | [10](../runbooks/10-base-os.md) |
| The two screens have unusable scaling | [Why Wayland](../README.md#why-wayland-specifically), then [00](../runbooks/00-preflight.md) |
| Camera missing in Firefox or Meet | [80](../runbooks/80-camera.md) |
| Headphones play music, calls are silent | [90](../runbooks/90-bluetooth-audio.md) |
| Hibernate never powers the machine off | [95](../runbooks/95-dgpu-sleep.md) |
| The pointer died but the keyboard still works | [BUG-013](BUGS.md) — re-seat the clipboard first |
| The Caps Lock LED dies the moment I release the key | [40](../runbooks/40-keyboard-mouse.md) — then [BUG-014](BUGS.md) |
| `Super+Enter` does not summon the agent | [20](../runbooks/20-hermes.md), then [30](../runbooks/30-guake-session-tray.md) |
| `Ctrl+Enter` labels nothing useful | [40](../runbooks/40-keyboard-mouse.md) — then [BUG-001 and BUG-002](BUGS.md) |
| Copy and paste in the agent terminal is unreliable | [BUG-003](BUGS.md) |
| `~/OneDrive` is missing after login | [70](../runbooks/70-onedrive.md) |
| `Super+T` does nothing, or Tailscale is stuck | [60](../runbooks/60-tailscale.md) |
| A tray icon has vanished | [30](../runbooks/30-guake-session-tray.md) |
| "Is this machine even what the guide assumes?" | [00](../runbooks/00-preflight.md) |

## For an agent

The repo is built so an agent can execute it without you reading anything first:

```text
AGENT.md        the operating manual: recon, the loop, reporting, safety rules
manifest.json   module order, hardware gates, the verify command per module
verify/         one check per module, plus verify-all
```

The whole brief is one paragraph, at the top of [`../AGENT.md`](../AGENT.md):

> Read `AGENT.md` and `manifest.json`. Run `verify/verify-all`. Implement only the modules
> that are not green, in manifest order, one at a time, and stop to report after each.
> Never claim a module is done without its verify output.

## Hardware gates

Modules **10**, **80** and **95** are written against one machine: a Surface Book 1 with the
Performance Base. Each declares a `hardware_gate` in `manifest.json`, and the runbooks say
which parts generalise.

On any other laptop, modules **00–70 and 90** apply unchanged — that is the largest part of
the setup. The gated three are reported as skipped, not attempted.
