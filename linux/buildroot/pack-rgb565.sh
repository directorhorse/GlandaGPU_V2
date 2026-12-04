#!/usr/bin/env bash
set -euo pipefail

if [[ $# != 4 ]]; then
    echo "Usage: $0 BUILDROOT_SOURCE BUILDROOT_OUTPUT BOOT_BIN OUT_IMG" >&2
    exit 2
fi
project=$(cd -- "$(dirname -- "$0")/../.." && pwd)
source=$(realpath "$1")
build=$(realpath "$2")
boot=$(realpath "$3")
output=$(realpath -m "$4")
images="$build/images"
host="$build/host"

mkdir -p "$(dirname "$output")"
# Scratch only: publish the complete image via a same-filesystem rename.
scratch=$(mktemp -d "$(dirname "$output")/.glanda-pack.XXXXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
mkdir "$scratch/input" "$scratch/root" "$scratch/out"

"$host/bin/dtc" -@ -Wno-avoid_unnecessary_addr_size -Wno-interrupts_property \
    -I dts -O dtb -o "$scratch/glanda-drm.dtbo" "$project/linux/drm/glanda-drm.dts"
"$host/bin/fdtoverlay" -i "$images/system.dtb" -o "$scratch/input/system.dtb" \
    "$scratch/glanda-drm.dtbo"
cp "$boot" "$scratch/input/boot.bin"
cp "$images/u-boot.img" "$images/uImage" "$images/rootfs.ext4" "$scratch/input/"
cp "$project/linux/buildroot/rgb565-extlinux.conf" "$scratch/input/extlinux.conf"
# Require the matching image content before publishing it.
test "$("$host/bin/fdtget" "$scratch/input/system.dtb" /axi/gpu@43c00000 compatible)" \
    = 'glanda,zedboard-gpu-rgb565'
export PATH="$host/bin:$host/sbin:$PATH"
genimage --rootpath "$scratch/root" --tmppath "$scratch/tmp" \
    --inputpath "$scratch/input" --outputpath "$scratch/out" \
    --config "$source/board/zynq/genimage.cfg"

mv -f -- "$scratch/out/sdcard.img" "$output"
cp "$scratch/input/system.dtb" "$(dirname "$output")/system-glanda-rgb565.dtb"
