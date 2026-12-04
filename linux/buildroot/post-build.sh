#!/bin/sh
# Buildroot post-build hook. Pass the directory containing linux/drm as its
# first script argument in BR2_ROOTFS_POST_BUILD_SCRIPT_ARGS.
set -eu

target=$1
project=$2
kernel="$BUILD_DIR/linux-custom"
toolchain="$HOST_DIR/bin/arm-linux-"
module="$BUILD_DIR/glanda-drm"
release=$(cat "$kernel/include/config/kernel.release")

mkdir -p "$module"
cp -R "$project/linux/drm/." "$module/"
make -C "$kernel" M="$module" ARCH=arm CROSS_COMPILE="$toolchain" W=1 modules
install -D -m 0644 "$module/glanda_v2_drm.ko" \
    "$target/lib/modules/$release/extra/glanda_v2_drm.ko"
"$toolchain"strip --strip-debug "$target/lib/modules/$release/extra/glanda_v2_drm.ko"
"$HOST_DIR/sbin/depmod" -b "$target" "$release"

"$toolchain"gcc -Os -Wall -Wextra -Werror -D_FILE_OFFSET_BITS=64 -Wl,-s \
    "$module/smoke.c" -o "$module/glanda-smoke"
install -D -m 0755 "$module/glanda-smoke" "$target/usr/bin/glanda-smoke"
install -D -m 0755 "$project/linux/buildroot/S40glanda" "$target/etc/init.d/S40glanda"

entry='tty1::respawn:/sbin/getty 0 tty1 linux'
if ! grep -qFx "$entry" "$target/etc/inittab"; then
    printf '\n%s\n' "$entry" >> "$target/etc/inittab"
fi
