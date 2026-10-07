#!/bin/bash
mpv --vo=gpu \
    --gpu-context=drm \
    --hwdec=no \
    --vd-lavc-threads=4 \
    --opengl-pbo \
    --fbo-format=rgba8 \
    --gpu-shader-cache-dir=/tmp \
    --scale=nearest \
    --dscale=nearest \
    --cscale=nearest \
    --keepaspect=no \
    --video-sync=audio \
    --glsl-shader=~/C1/s36.glsl \
    --term-status-msg="FPS: \${estimated-vf-fps} | Dropped: \${frame-drop-count}" \
    --terminal=yes \
    "$@"
