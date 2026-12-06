# Known limits

Everything here was measured on this machine, not guessed. Each entry is: what you see,
why it happens, what was tried, what the compromise is. If a limit is missing from this
file, it is a bug in this repo, not a working feature.

| Area | State | Compromise |
|---|---|---|
| Camera | works, 1280×720, uncalibrated | `gamma=1.6` + saturation; lighting the subject matters more than any filter |
| Bluetooth calls | HFP playback dead | A2DP for music, laptop mic for calls, never select the headset mic |
| Discrete GPU | not enumerated at all | none available — the attached base offers no GPU (see 95) |
| Suspend | s2idle works, session survives | ~2–4 %/h while asleep; no S3 exists on this firmware |
| Hibernate | works, including from the lid, repeatedly | needs `shutdown` mode plus the iptsd hold; ~17–40 s to resume |
| Secure Boot | disabled | linux-surface works with MOK enrolment, but this box took the short path |
| Disk encryption | **not enabled** | the one thing to do differently — installer-time only (see 05) |
| Touch/pen | works (`iptsd`) | none |
| OneDrive | works, on-demand | async upload; no Files-app badges; Personal Vault excluded |

---

## Camera: 720p and flat colour

**Symptom.** The camera works in Firefox and Meet, but it tops out at 1280×720, midtones are
dark, colour is flat, and shadows are noisy.

**Why.** The sensors (`ov5693` front, `ov8865` rear) are raw Bayer sensors behind Intel's
IPU3 CIO2. libcamera's IPU3 IPA ships **no calibration file** for either sensor at any
released version — only `uncalibrated.yaml`. So the ISP runs without tone curves, AWB
matrices, lens shading, or denoise. Windows looks better because Intel's Windows ISP ships
full tuning. Separately, the IPU3 viewfinder stream caps at 720p regardless of sensor
resolution.

**Tried.** Chasing the `ov5693.yaml not found` warning (it is harmless — libcamera falls
back and streams); looking for gain/AE controls (only `ExposureTime` and `TestPatternMode`
are exposed); higher resolutions (refused by the pipeline).

**Compromise.** A GStreamer chain with `gamma=1.6` and `videobalance saturation=1.35
contrast=1.05`. Measured: baseline frame YAVG 84 / SATAVG 10.6 → corrected YAVG 127 /
SATAVG 12.8. `gamma 2.0` is blown out. Cost ~22% of one core at 720p30, halved at 15 fps.

→ `runbooks/80-camera.md`

## Bluetooth: the microphone is fine, the speaker is not

**Symptom.** Music plays. Calls are silent.

**Why.** On the Marvell 88W8897, HFP **capture works** (clean 16 s recording) but HFP
**playback is silent** in both mSBC and CVSD, even with the phone's Bluetooth off. The
journal shows `hci0: corrupted SCO packet` and `SCO packet for unknown connection handle`,
clustered around the A2DP ↔ HFP profile switch. That is why a record test looks healthy
while a real call is dead.

**Tried.** Both codecs, phone-Bluetooth off (rules out multipoint), profile switching by
name via `EnumProfile`.

**Compromise.** The headset is A2DP-only. Speaker = headset, microphone = built-in. Selecting
the headset mic switches the card to HFP and playback goes silent — that is the trap that
looks like "Meet has no audio".

→ `runbooks/90-bluetooth-audio.md`

## Discrete GPU: there is nothing to detect

**Symptom.** `lspci` shows only Intel HD 520. `surface dgpu id` → `Error: No discrete GPU
found`. Every NVIDIA guide starts one step too late.

**Why.** The base is attached (two batteries) and the power switch node exists and is bound
(`MSHW0041:00/dgpu_power` → `surfacebook1_dgpu_switch`), but `nouveau` is installed,
unblacklisted and **not loaded**, and no proprietary driver exists. Nothing claims the
device, so the firmware never closes the switch, the PCIe slot stays empty, and the card is
invisible — not misdetected, just unpowered.

**Tried.** `surface dgpu id` / `get-power-state` (both: no GPU), module inspection
(`nouveau.ko` present), PCIe rescan, and `scripts/dgpu-probe.sh`, which forces the switch
closed and re-scans.

**Compromise.** If the probe never produces a `10de:` device, the attached base has no
discrete GPU — a standard base, or a dead card. This machine is Intel-only, with everything
that follows: no CUDA, no GPU encode, no games.

→ `runbooks/95-dgpu-sleep.md`

## Sleep: s2idle works, and the session survives

**Symptom (historical).** Until late 2026 a lid close ended the GNOME session: `gnome-shell`
segfaulted one second after `Suspending...`, the session tore down, and wake landed on the GDM
login screen. Two of the three suspends recorded that month did this (BUG-004).

**What it does now.** Measured on 2026-12-05, three suspends in one session — 17 minutes, and
two 3-minute cycles through the hybrid path:

```
16:43:48  kernel: PM: suspend entry (s2idle)
17:00:50  kernel: PM: suspend exit              ← 17 min
          tailscaled: time jump detected (slept 17m2s), probably wake from sleep
```

`gnome-shell` kept its PID across the suspend, the screen locked and unlocked in place, and
`iptsd`, `neru` and tailscale re-initialised themselves. The apport crash has not recurred, so
BUG-004 is closed — with the cause marked unproven rather than guessed.

**Drain.** Roughly 2–4 %/h in `s2idle`, measured across those suspends on the internal panel at
2× scale; the awake rate at the same time was ~12–15 %/h. Not a day of standby, not a disaster.

**Compromise.** Lid close is plain `s2idle` (`HandleLidSwitch=suspend`). There is no S3 to pick:
the firmware advertises `S0 S4 S5` only, so "deep" sleep does not exist here.

→ `runbooks/95-dgpu-sleep.md`

## Hibernate: it works, including from the lid

**What works.** Measured end to end on 2026-12-05, 19:49–20:10: lid closed → `s2idle` for three
minutes → RTC alarm → hibernate → machine off for 17 minutes → lid opened → session restored.
Evidence: `tailscaled: time jump detected (slept 20m23s)`, `PM: hibernation: hibernation exit`,
**no** `Couldn't hibernate` (which is what systemd logs when it falls back to suspending), the
same boot id, and swap back to `0 B`.

**What it takes.** `scripts/hibernate-setup.sh` applies all of it: a swap area at least as large
as RAM, `resume=` plus `resume_offset=` on the command line, `HibernateMode=shutdown`, and the
`iptsd` hold.

**The three things that had to be fixed**, in the order they bit:

| Failure | Symptom | Fix |
|---|---|---|
| `HibernateMode=platform` | ACPI S4 entry returns immediately, no image | `HibernateMode=shutdown` — write the image, power off normally, let the initramfs resume it |
| `iptsd` spinning after a resume | `Freezing user space processes failed after 20.006 seconds`, no image | stop it before the transition **and** block udev from restarting it (`/run/iptsd-hold` + `60-iptsd-hold.rules`); a pre-suspend stop alone is useless, because the IPTS device re-enumerates on resume and udev starts the daemon again about a second before the hibernate step |
| a stuck hold flag | touchscreen dead after the resume | release runs out-of-band (`systemd-run`), plus `iptsd-hold-expire.timer` as a five-minute safety net |

**Repeated cycles work.** The 2026-12-05 session hibernated twice in the *same* boot: 19:53
(gap of 17 min, resumed 20:10) and 21:07 — the latter off for **12 hours** (`tailscaled: slept
12h32m50s`, `PM: hibernation: hibernation exit` at 09:10 the next morning, boot id unchanged).
Both had `iptsd` held off for the transition.

That settles an earlier misreading: attempts that took the kernel's `Hibernation image restored
successfully` branch were not hitting a "one hibernate per boot" limit — they were the ones where
`iptsd` was still running, interfering with the transition. With the hold in place, cycles repeat.

**Security note.** Hibernate writes RAM — keyring, tokens, terminal scrollback — to `swap.img` in
plaintext, on a disk with no LUKS, and it stays there after resume. Suspend keeps that material
in volatile RAM only.

→ `runbooks/95-dgpu-sleep.md`, `scripts/hibernate-setup.sh`

## Disk encryption: not done, cannot be done in place

**Symptom.** `lsblk` shows plain ext4. `mokutil --sb-state` says Secure Boot is disabled, and
a TPM2 is present but unused.

**Why it matters.** A login password protects a running system. A powered-off laptop with an
unencrypted NVMe is readable by anyone with a screwdriver.

**Why it is listed as a limit and not a task.** `cryptsetup reencrypt` needs an unmounted
filesystem. A live root cannot be encrypted in place, so this is an **installer-time**
decision. The repo therefore puts it at module 05, before anything else, and states the
TPM trade-off honestly: TPM-only unlock protects the disk, not the machine.

→ `runbooks/05-disk-encryption.md`
