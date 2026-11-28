#!/bin/bash
# Feed the Surface Book front IPU3 sensor (ov5693, CAMF) into /dev/video42.
# libcamera ships no tuning data for this sensor (no ov5693.yaml upstream), so
# the ISP output is dark, flat and desaturated. gamma + videobalance correct
# that in NV12 (no extra conversion); only the final YUY2 conversion is needed.
exec /usr/bin/gst-launch-1.0 -e \
  libcamerasrc camera-name='\\_SB_.PCI0.I2C2.CAMF' \
  ! video/x-raw,width=1280,height=720,framerate=30/1 \
  ! gamma gamma=1.6 \
  ! videobalance saturation=1.35 contrast=1.05 \
  ! videoconvert \
  ! video/x-raw,format=YUY2 \
  ! v4l2sink device=/dev/video42 sync=false
