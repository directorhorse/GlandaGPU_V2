// SPDX-License-Identifier: GPL-2.0-only
#include <linux/iopoll.h>
#include <drm/drm_drv.h>
#include <drm/drm_file.h>
#include <drm/drm_gem_dma_helper.h>
#include <drm/drm_print.h>

#include "glanda_drv.h"
#include "uapi/glanda_drm.h"

static int glanda_alloc(struct drm_device *drm, struct drm_file *file,
			u32 *handle, u64 *size)
{
	struct drm_gem_dma_object *dma;
	int ret;

	dma = drm_gem_dma_create(drm, GLANDA_BYTES);
	if (IS_ERR(dma))
		return PTR_ERR(dma);

	if (!glanda_valid_dma(dma->dma_addr)) {
		ret = -ERANGE;
		goto put;
	}

	ret = drm_gem_handle_create(file, &dma->base, handle);
	if (!ret)
		*size = dma->base.size;
put:
	drm_gem_object_put(&dma->base);
	return ret;
}

int glanda_dumb_create(struct drm_file *file, struct drm_device *drm,
		       struct drm_mode_create_dumb *args)
{
	if (args->width != GLANDA_W || args->height != GLANDA_H || args->bpp != 16)
		return -EINVAL;

	args->pitch = GLANDA_PITCH;
	return glanda_alloc(drm, file, &args->handle, &args->size);
}

int glanda_create_ioctl(struct drm_device *drm, void *data, struct drm_file *file)
{
	struct drm_glanda_create *args = data;

	args->pitch = GLANDA_PITCH;
	return glanda_alloc(drm, file, &args->handle, &args->size);
}

int glanda_mmap_ioctl(struct drm_device *drm, void *data, struct drm_file *file)
{
	struct drm_glanda_mmap *args = data;

	if (args->pad)
		return -EINVAL;
	return drm_gem_dumb_map_offset(file, drm, args->handle, &args->offset);
}

static int glanda_wait_idle(struct glanda_device *gdev)
{
	u32 status;

	return readl_poll_timeout(gdev->regs + GL_STATUS, status,
				  !(status & GL_BUSY), 100, 500000);
}

static void glanda_release_render(struct glanda_device *gdev)
{
	if (gdev->render_hold) {
		drm_gem_object_put(gdev->render_hold);
		gdev->render_hold = NULL;
	}
}

int glanda_submit_ioctl(struct drm_device *drm, void *data, struct drm_file *file)
{
	struct glanda_device *gdev = to_glanda(drm);
	struct drm_glanda_submit *args = data;
	struct drm_gem_dma_object *dma;
	struct drm_gem_object *obj;
	u32 pending;
	int idx, ret;

	if (args->pad || args->op < GLANDA_OP_CLEAR || args->op > GLANDA_OP_LINE ||
	    (args->x0 | args->y0 | args->x1 | args->y1) > 1023 || args->color > 0xffff)
		return -EINVAL;

	obj = drm_gem_object_lookup(file, args->handle);
	if (!obj)
		return -ENOENT;

	/* This ABI only accepts driver-owned, contiguous DMA objects. */
	dma = to_drm_gem_dma_obj(obj);
	if (obj->import_attach || obj->size < GLANDA_BYTES ||
	    !glanda_valid_dma(dma->dma_addr)) {
		ret = -EINVAL;
		goto put;
	}
	if (!drm_dev_enter(drm, &idx)) {
		ret = -ENODEV;
		goto put;
	}
	ret = mutex_lock_interruptible(&gdev->render_lock);
	if (ret)
		goto exit;

	ret = glanda_wait_idle(gdev);
	if (ret)
		goto unlock;
	glanda_release_render(gdev);
	glanda_write(gdev, GL_PENDING, GL_IRQ_DONE | GL_IRQ_WRITE);
	glanda_write(gdev, GL_DRAW_BASE, lower_32_bits(dma->dma_addr));
	glanda_write(gdev, GL_COORD0, args->x0 | (args->y0 << 16));
	glanda_write(gdev, GL_COORD1, args->x1 | (args->y1 << 16));
	glanda_write(gdev, GL_COLOR, args->color);

	/* Publish all CPU writes before handing the buffer to the GPU. */
	dma_wmb();
	glanda_write(gdev, GL_CMD, GL_START | args->op);
	ret = readl_poll_timeout(gdev->regs + GL_PENDING, pending,
				 pending & GL_IRQ_DONE, 100, 1000000);
	if (ret && glanda_wait_idle(gdev)) {
		/* Keep a timed-out buffer allocated while hardware might still DMA. */
		drm_gem_object_get(obj);
		gdev->render_hold = obj;
	} else if (pending & GL_IRQ_WRITE) {
		ret = -EIO;
	}
unlock:
	mutex_unlock(&gdev->render_lock);
exit:
	drm_dev_exit(idx);
put:
	drm_gem_object_put(obj);
	return ret;
}

void glanda_render_quiesce(struct glanda_device *gdev)
{
	mutex_lock(&gdev->render_lock);
	if (!glanda_wait_idle(gdev))
		glanda_release_render(gdev);
	else
		drm_err(&gdev->drm, "GPU still busy; retaining the DMA buffer\n");
	mutex_unlock(&gdev->render_lock);
}
