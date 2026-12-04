/* SPDX-License-Identifier: GPL-2.0 WITH Linux-syscall-note */
#ifndef GLANDA_DRM_UAPI_H
#define GLANDA_DRM_UAPI_H

#include <drm/drm.h>

/* All buffers are 640x480, linear RGB565, with a 1280-byte pitch. */
struct drm_glanda_create {
	__u32 handle;
	__u32 pitch;
	__u64 size;
};

struct drm_glanda_mmap {
	__u32 handle;
	__u32 pad;
	__u64 offset;
};

#define GLANDA_OP_CLEAR 1
#define GLANDA_OP_RECT  2
#define GLANDA_OP_LINE  3

/* Synchronous. Coordinates are unsigned 10-bit values, color is RGB565.
 * For RECT, x1/y1 are width/height. For LINE they are the end point.
 */
struct drm_glanda_submit {
	__u32 handle;
	__u32 op;
	__u32 x0;
	__u32 y0;
	__u32 x1;
	__u32 y1;
	__u32 color;
	__u32 pad;
};

#define DRM_GLANDA_CREATE 0x00
#define DRM_GLANDA_MMAP   0x01
#define DRM_GLANDA_SUBMIT 0x02

#define DRM_IOCTL_GLANDA_CREATE \
	DRM_IOWR(DRM_COMMAND_BASE + DRM_GLANDA_CREATE, struct drm_glanda_create)
#define DRM_IOCTL_GLANDA_MMAP \
	DRM_IOWR(DRM_COMMAND_BASE + DRM_GLANDA_MMAP, struct drm_glanda_mmap)
#define DRM_IOCTL_GLANDA_SUBMIT \
	DRM_IOW(DRM_COMMAND_BASE + DRM_GLANDA_SUBMIT, struct drm_glanda_submit)

#endif
