#!/bin/bash
mpv --vo=gpu \
    --hwdec=no \
    --vd-lavc-threads=4 \
    --geometry=360x640 \
    --no-fs \
    --opengl-pbo \
    --fbo-format=rgba8 \
    --gpu-shader-cache-dir=/tmp \
    --scale=bilinear \
    --dscale=bilinear \
    --cscale=bilinear \
    --video-sync=audio \
    --glsl-shader=~/C1/s33.glsl \
    --term-status-msg="FPS: \${estimated-vf-fps} | Dropped: \${frame-drop-count} | VO: \${vo-drop-frame-count}" \
    --terminal=yes \
    "$@"
