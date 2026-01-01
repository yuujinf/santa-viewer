#!/bin/sh

if [ -z "$H" ]; then
    ffmpeg -i "$1" \
        -vf "scale=w=${W}:h=-1:force_original_aspect_ratio=decrease" \
        -b:v 10M \
        "$2"
elif [ -z "$W" ]; then
    ffmpeg -i "$1" \
        -vf "scale=w=-1:h=${H}:force_original_aspect_ratio=decrease" \
        -b:v 10M \
        "$2"
else
    ffmpeg -i "$1" \
        -vf "scale=w=${W}:h=${H}:force_original_aspect_ratio=decrease" \
        -b:v 10M \
        "$2"
fi
