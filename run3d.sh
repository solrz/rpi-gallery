#!/bin/bash
exec mpv --vo=gpu \
    --gpu-context=drm \
    --hwdec=drm-copy \
    --vd-lavc-threads=4 \
    --vf=fps=60 \
    --opengl-pbo \
    --fbo-format=rgba8 \
    --gpu-shader-cache-dir=/tmp \
    --scale=bilinear \
    --dscale=bilinear \
    --cscale=bilinear \
    --keepaspect=no \
    --video-sync=audio \
    --glsl-shader=~/C1/s37.glsl \
    --term-status-msg="FPS: \${estimated-vf-fps} | Dropped: \${frame-drop-count}" \
    --terminal=yes \
    --input-ipc-server=/tmp/mpv-socket \
    "$@"
