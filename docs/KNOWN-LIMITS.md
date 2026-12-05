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
| Hibernate | one per cold boot, manual only | `HibernateMode=shutdown` only; the lid → sleep → hibernate chain never completes |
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

## Hibernate: it works, but only once per cold boot

**What works.** With a swap area at least as large as RAM, `resume=` plus `resume_offset=` on
the kernel command line, and `HibernateMode=shutdown`, a deliberate hibernate writes the image,
powers off, and resumes into the *same* session. Measured once end to end: image written, ~90 s
powered off, session restored, boot id unchanged, swap released back to zero.

Two details decide it:

- **`platform` mode never works here.** ACPI S4 entry returns immediately
  (`ACPI: PM: Waking up from system sleep state S4`) with no image written. `shutdown` mode —
  write the image, power off normally, let the initramfs resume hook pick it up — is the only
  mode that resumes.
- **`iptsd` blocks the freeze.** After any resume it can be spinning inside the MEI driver and
  then refuses to freeze; `freeze_processes()` gives up after exactly 20 s and no image is
  written. A `system-sleep` hook stops the daemon before hibernate and restores it afterwards.

**What does not work.** The automatic chain — lid close → `s2idle` → RTC alarm → hibernate —
has never completed. The RTC wake fires on schedule, the hibernate step fails, and systemd falls
back to suspending, retrying every `HibernateDelaySec`. A *second* hibernate in the same boot
does not even try: the kernel takes its `Hibernation image restored successfully` branch
without a power cycle.

**Compromise.** Hibernate is a deliberate command, not a policy: use it when you want the
machine cold and the session back. Do not wire it to the lid.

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
