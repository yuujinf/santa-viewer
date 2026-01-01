#!/bin/sh

targetdir=$1
if [ -z $targetdir ]; then
    echo "no targetdir"
    exit 1
fi
destdir="${targetdir}_SHRINK5"

echo "targetdir: ${targetdir}"
echo "destdir: ${destdir}"

rm -rf "$destdir"
# mkdir -p "$destdir"

for dr in `ls "${targetdir}"`; do
    subdir="$targetdir/$dr"
    destsub="$destdir/$dr"

    IFS=$'\n'
    for ln in $(ls "$subdir"); do
        item="$subdir/$ln"
        destitem="$destsub/$ln"
        echo "$item"
        echo "$destitem"

        mkdir -p "$destsub"

        ffmpeg -i "$item" \
            -vf "scale=w=1920:h=1080:force_original_aspect_ratio=decrease" \
            -b:v 10M \
            "$destitem" >&/dev/null
    done
done
