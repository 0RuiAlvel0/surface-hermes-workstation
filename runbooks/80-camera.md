# 80 — The camera: making an IPU3 sensor behave like a webcam

**Goal:** a working camera in Firefox/Meet, at 720p, that is off when you are not using it.
**Applies to:** Surface Book 1 (also Book 2 / Laptop 1–3 with IPU3). **Time:** 40 min.

## Why it is not a webcam

The front and rear cameras sit behind Intel's **IPU3 CIO2** with raw Bayer sensors
(`ov5693` front, `ov8865` rear, `ov7251` IR). There is **no `/dev/video` node a browser can
use**: the raw sensor needs an ISP pipeline to become YUV frames. The `ipu3-imgu` nodes are
internal ISP pipes, not webcams.

The working path is therefore a chain, and every link can fail:

```
ov5693 sensor → libcamera (IPU3 IPA) → GStreamer → v4l2loopback → /dev/video42 → browser
```

## Preconditions

```bash
cam -l      # libcamera must see "Internal front/back camera"
```

The error `Configuration file 'ov5693.yaml' not found for IPA module 'ipu3'` is **noise**.
libcamera falls back to uncalibrated tuning and streams fine. Do not chase it.

## Do

1. **Packages.**

```bash
sudo apt install -y libspa-0.2-libcamera v4l2loopback-dkms v4l-utils gstreamer1.0-tools
sudo modprobe v4l2loopback
```

2. **Module options** — `/etc/modprobe.d/v4l2loopback.conf`:

```
options v4l2loopback video_nr=42,43 card_label=SurfaceFrontCamera,SurfaceBackCamera exclusive_caps=1 max_buffers=4
```

`exclusive_caps=1` means the device only advertises capture formats while something is
producing frames. That is what makes "camera off" mean *off*.

3. **Load it at boot** — `/etc/modules-load.d/v4l2loopback.conf`:

```
v4l2loopback
```

Without this the bridge service fails after a reboot, because the module is not
auto-loaded. This is the single most common way this setup "works until you restart".

4. **The bridge** (user service, `systemd/surface-camera-front.service`):

```bash
gst-launch-1.0 -e libcamerasrc camera-name='\\_SB_.PCI0.I2C2.CAMF' \
  ! video/x-raw,width=1280,height=720,framerate=30/1 \
  ! gamma gamma=1.6 ! videobalance saturation=1.35 contrast=1.05 \
  ! videoconvert ! video/x-raw,format=YUY2 \
  ! v4l2sink device=/dev/video42 sync=false
```

Three details that cost an hour each if you get them wrong:

- **`camera-name` needs TWO backslashes** (`'\\_SB_…'`) in shell, script, or unit. One gets
  eaten by GStreamer's parser and you get *"Could not find a camera named '_SB_…'"*.
- **v4l2loopback 0.12.7 accepts only YUYV-style formats** (no NV12), so `videoconvert` is
  mandatory. It costs ~20% of one core at 720p30; drop to `framerate=15/1` or 640×480 to
  halve it.
- `gamma` and `videobalance` both accept NV12, so putting them *before* `videoconvert`
  avoids an extra conversion.

5. **Firefox must be forced off the PipeWire camera portal.**

The GNOME 46 camera portal on this box cannot attach its permission dialog
(*"Failed to associate portal window with parent window"*), so every `getUserMedia` returns
`NotAllowedError` even with the camera enumerated. In the profile's `user.js`:

```js
user_pref("media.webrtc.camera.allow-pipewire", false);
```

`user.js` (not `prefs.js`) survives restarts and overrides the UI. With it false, Firefox
opens `/dev/video42` directly and lists it as **SurfaceFrontCamera**. Restart Firefox, then
allow the camera when Meet asks.

6. **Make it on demand — this is a privacy control, not a convenience.**

A bridge that always runs keeps the sensor (and its hardware LED) live 24/7 at ~22% of a
core. Instead:

- `scripts/surface-cam-toggle.sh` starts/stops the bridge — bound to `Super+C` (module 50).
- `surface-camera-idle.timer` runs every minute; the checker `fuser`s `/dev/video42`, and
  anything other than the service's own `MainPID` counts as a consumer. Two consecutive
  idle checks stop the bridge, so it turns itself off ~2 min after the last app releases it.

```bash
./install.sh --module 80
systemctl --user enable --now surface-camera-idle.timer
```

## Verify

```bash
./verify/80-camera.sh
```

Functional proof without a browser:

```bash
systemctl --user start surface-camera-front.service
sleep 3
ffmpeg -f v4l2 -i /dev/video42 -frames:v 1 /tmp/frame.jpg && echo "got a frame"
```

Then look at the image. A dark, flat, slightly noisy picture of your ceiling is a **pass**
for this module; see the quality ceiling below.

## What you do not get (the compromise)

- **1280×720 maximum.** The IPU3 viewfinder stream caps there regardless of sensor
  resolution. `ScalerCrop` reports up to 2592×1944 and output formats stop at 720p.
- **No proper tuning.** libcamera's IPU3 IPA ships **no calibration file** for
  ov5693/ov8865 at any released version — upstream only has `uncalibrated.yaml`. The ISP
  therefore runs without tone curves, AWB matrices, lens shading, or denoise: dark
  midtones, flat colour, shadow noise. Windows looks better because Intel's Windows ISP
  ships full tuning. Measured on this machine: baseline frame YAVG 84 / SATAVG 10.6; with
  `gamma=1.6` + saturation 1.35 the same frame is YAVG 127 / SATAVG 12.8 — visibly normal.
  `gamma 2.0` is already blown out; 1.6 is the sweet spot.
- **Only `ExposureTime` and `TestPatternMode` are exposed as controls.** No gain, no AE
  region, no manual AWB.
- **Lighting the subject's face matters more than any filter**, because the uncalibrated AE
  meters the whole scene.

## Rollback

```bash
systemctl --user disable --now surface-camera-idle.timer
systemctl --user stop surface-camera-front.service
sudo rm /etc/modprobe.d/v4l2loopback.conf /etc/modules-load.d/v4l2loopback.conf
```

## Notes

- While the bridge is stopped the device is **invisible** to apps. Start it *before* opening
  Meet, and reload the tab if it was already open — Firefox caches its device list and will
  not notice the camera appearing later.
- Restarting `xdg-desktop-portal` and immediately touching the camera can hang. If you must
  restart portals, restart `xdg-desktop-portal-gnome` first, wait, then the base portal.
- Diagnostic that settles "is it the camera or the app": a local page that enumerates
  devices, calls `getUserMedia`, draws a canvas frame and POSTs it to a tiny HTTP server.
  `getSettings` reporting `frameRate:15, width:1280, height:720` proves the whole path.

---

[← 70 · OneDrive](70-onedrive.md) · [All modules](../docs/README.md) · [90 · Bluetooth audio →](90-bluetooth-audio.md)
<!-- module-nav -->
