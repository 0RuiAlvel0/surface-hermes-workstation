#!/bin/bash
# Feed the Surface Book rear IPU3 sensor (ov8865, CAMR) into /dev/video43.
# Same uncalibrated-ISP compensation as the front camera.
exec /usr/bin/gst-launch-1.0 -e \
  libcamerasrc camera-name='\\_SB_.PCI0.I2C3.CAMR' \
  ! video/x-raw,width=1280,height=720,framerate=30/1 \
  ! gamma gamma=1.6 \
  ! videobalance saturation=1.35 contrast=1.05 \
  ! videoconvert \
  ! video/x-raw,format=YUY2 \
  ! v4l2sink device=/dev/video43 sync=false
