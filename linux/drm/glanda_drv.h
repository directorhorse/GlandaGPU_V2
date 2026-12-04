/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef GLANDA_DRV_H
#define GLANDA_DRV_H

#include <linux/bitops.h>
#include <linux/dma-mapping.h>
#include <linux/io.h>
#include <linux/mutex.h>
#include <linux/spinlock.h>
#include <drm/drm_connector.h>
#include <drm/drm_device.h>
#include <drm/drm_simple_kms_helper.h>

#define GLANDA_W	640
#define GLANDA_H	480
#define GLANDA_PITCH	(GLANDA_W * 2)
#define GLANDA_BYTES	(GLANDA_PITCH * GLANDA_H)

#define GL_STATUS	0x000
#define GL_CMD		0x004
#define GL_COORD0	0x008
#define GL_COORD1	0x00c
#define GL_COLOR	0x010
#define GL_PENDING	0x014
#define GL_IRQ_ENABLE	0x018
#define GL_DRAW_BASE	0x01c
#define GL_ID		0x020
#define GL_SCAN_ENABLE	0x100
#define GL_SCAN_BASE	0x104
#define GL_ACTIVE_BASE	0x108
#define GL_SCAN_STATUS	0x10c

#define GL_BUSY		BIT(0)
#define GL_START	BIT(4)
#define GL_IRQ_DONE	BIT(0)
#define GL_IRQ_VBLANK	BIT(1)
#define GL_IRQ_WRITE	BIT(2)
#define GL_IRQ_READ	BIT(3)
#define GL_IRQ_STARVED	BIT(4)

struct glanda_device {
	struct drm_device drm;
	void __iomem *regs;
	struct drm_simple_display_pipe pipe;
	struct drm_connector connector;
	struct drm_display_mode mode;
	struct mutex render_lock;
	struct drm_gem_object *render_hold;
	struct drm_framebuffer *scan_fb;
	struct drm_framebuffer *pending_fb;
	spinlock_t irq_lock;
	u32 irq_mask;
	bool scan_fault;
	int irq;
};

static inline struct glanda_device *to_glanda(struct drm_device *drm)
{
	return container_of(drm, struct glanda_device, drm);
}

static inline u32 glanda_read(struct glanda_device *gdev, u32 reg)
{
	return readl(gdev->regs + reg);
}

static inline void glanda_write(struct glanda_device *gdev, u32 reg, u32 val)
{
	writel(val, gdev->regs + reg);
}

static inline bool glanda_valid_dma(dma_addr_t addr)
{
	return !(addr & 63) && addr >= 0x00100000 && addr <= 0x20000000 - GLANDA_BYTES;
}

int glanda_dumb_create(struct drm_file *file, struct drm_device *drm,
		       struct drm_mode_create_dumb *args);
int glanda_create_ioctl(struct drm_device *drm, void *data, struct drm_file *file);
int glanda_mmap_ioctl(struct drm_device *drm, void *data, struct drm_file *file);
int glanda_submit_ioctl(struct drm_device *drm, void *data, struct drm_file *file);
void glanda_render_quiesce(struct glanda_device *gdev);
int glanda_kms_init(struct glanda_device *gdev, u32 pixel_clock_hz);
int glanda_scan_stop(struct glanda_device *gdev);

#endif
