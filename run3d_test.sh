#!/bin/bash
# Usage: ~/run3d_test.sh <width> <height> <video>
# Example: ~/run3d_test.sh 720 1280 video.mp4

W=${1:-720}
H=${2:-1280}
VIDEO=${3:-~/C1/sample.mp4}

mpv --vo=gpu \
    --hwdec=no \
    --vd-lavc-threads=4 \
    --geometry=${W}x${H} \
    --no-keepaspect \
    --no-fs \
    --opengl-pbo \
    --fbo-format=rgba8 \
    --gpu-shader-cache-dir=/tmp \
    --scale=bilinear \
    --dscale=bilinear \
    --cscale=bilinear \
    --video-sync=audio \
    --glsl-shader=~/C1/s33.glsl \
    --term-status-msg="Res: ${W}x${H} | FPS: \${estimated-vf-fps} | Dropped: \${frame-drop-count}" \
    --terminal=yes \
    "$VIDEO"
