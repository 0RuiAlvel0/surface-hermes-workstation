# 90 — Bluetooth audio: what works, what does not, and the arrangement that does

**Goal:** headphones that play music reliably, a microphone that works on calls, and no
mystery silence.
**Time:** 15 min.

## The finding

The Marvell 88W8897 combo chip on this machine has a broken **HFP playback** path.
Measured, repeatedly:

- **HFP capture works** — the headset mic records clean, 16 s, no dropouts.
- **HFP playback is silent**, in both mSBC and CVSD, with the phone's Bluetooth switched off
  (which rules out multipoint weirdness).
- **A2DP playback works.**

The journal shows the damage: `hci0: corrupted SCO packet`, `SCO packet for unknown
connection handle` — clustered around the **A2DP ↔ HFP profile switch**. That is why a plain
"record a test clip" looks healthy while a real call is silent.

**So the headset is usable as A2DP headphones, not as a call headset.** That is the
compromise. Do not spend an evening on firmware dumps trying to beat it.

## The arrangement that works

- Headset card pinned to **`a2dp-sink`**; default sink = the headset.
- Default source = **built-in laptop mic**.
- In Meet/Firefox: **Microphone = Built-in Audio**, **Speaker = your headset**.
- **Never select the headset microphone.** Opening it switches the card to HFP and
  playback goes silent. This is the trap that looks like "Meet has no audio".

## Do

1. **Pair and trust** (once):

```bash
bluetoothctl
> power on
> agent on
> scan on
> pair <MAC>
> trust <MAC>
> connect <MAC>
> quit
```

2. **Pin the profile.** Resolve the card and sink ids from `pw-dump` — ids change on every
   reconnect, and the device name uses underscores for the MAC
   (`bluez_card.AC_80_0A_7B_16_BF`):

```bash
pw-dump | grep -B2 -A8 bluez_card
pw-metadata           # confirm the profile actually applied
```

Set the profile **by name** via `EnumProfile` with `pactl`-free tooling (`pactl` is not
installed here; use `wpctl` / `pw-dump` / `pw-metadata`).

3. **Set defaults.**

```bash
wpctl status                     # find sink/source ids
wpctl set-default <sink-id>
set-default <source-id>          # built-in mic
```

4. **Test correctly.** Distinguish A2DP from HFP with **patterns** (double beep vs long
   beep), not pitch — nobody reliably tells 440 from 880 Hz. Play to the sink explicitly:

```bash
pw-play --target <sink-id> /usr/share/sounds/alsa/Front_Center.wav
```

## Detect / Verify

```bash
./verify/90-bluetooth-audio.sh
```

Expect bluetooth active, bluez tools, `wpctl` present. With no headset connected the module
prints an advisory — nothing to check.

## Rollback

Nothing to roll back: this module sets defaults, it does not patch anything.

## Notes — two traps that cost real time

- **Do not write `bluez5.headset-roles = { }` into `bluetooth.lua.d`.** The hyphen is a Lua
  syntax error and it takes the entire audio graph down — you get "Dummy Output" and no
  sound at all. If you want to hide HFP, use the table form and **validate the file** before
  restarting wireplumber.
- **Music stutter is a different bug** from silent HFP. It stacks from three things here:
  LDAC is the default codec (96 kHz sink, 48 kHz graph, 44.1 kHz Spotify) on a chip that
  shares its radio with Wi-Fi; PipeWire runs **without realtime priority** (`Max realtime
  priority 0`, all `SCHED_OTHER`, `rtkit-daemon` disabled); and the Spotify snap renders
  through XWayland on a 2×-scaled dual-monitor desktop, burning ~20% of a core on audio
  alone. Test 5 GHz Wi-Fi and a lower codec before adding buffers.

Diagnosing audio properly (realtime priority, xrun counters, PSI, codec airtime) is its own
skill: `linux-audio-dropout-diagnostics`.

---

[← 80 · Camera](80-camera.md) · [All modules](../docs/README.md) · [95 · dGPU + sleep →](95-dgpu-sleep.md)
<!-- module-nav -->
