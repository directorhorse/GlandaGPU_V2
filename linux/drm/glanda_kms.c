// SPDX-License-Identifier: GPL-2.0-only
#include <linux/iopoll.h>
#include <drm/drm_atomic.h>
#include <drm/drm_atomic_helper.h>
#include <drm/drm_fourcc.h>
#include <drm/drm_framebuffer.h>
#include <drm/drm_fb_dma_helper.h>
#include <drm/drm_gem_dma_helper.h>
#include <drm/drm_gem_framebuffer_helper.h>
#include <drm/drm_modeset_helper_vtables.h>
#include <drm/drm_probe_helper.h>
#include <drm/drm_print.h>
#include <drm/drm_vblank.h>

#include "glanda_drv.h"

static const struct drm_display_mode fixed_mode = {
	DRM_MODE("640x480", DRM_MODE_TYPE_DRIVER | DRM_MODE_TYPE_PREFERRED, 25200,
		 640, 656, 752, 800, 0, 480, 490, 492, 525, 0,
		 DRM_MODE_FLAG_NHSYNC | DRM_MODE_FLAG_NVSYNC),
};

static int glanda_get_modes(struct drm_connector *connector)
{
	struct glanda_device *gdev = to_glanda(connector->dev);
	struct drm_display_mode *mode;

	mode = drm_mode_duplicate(connector->dev, &gdev->mode);
	if (!mode)
		return 0;
	drm_mode_probed_add(connector, mode);
	return 1;
}

static enum drm_connector_status glanda_detect(struct drm_connector *connector,
					       bool force)
{
	return connector_status_connected;
}

static const struct drm_connector_helper_funcs connector_helpers = {
	.get_modes = glanda_get_modes,
};

static const struct drm_connector_funcs connector_funcs = {
	.detect = glanda_detect,
	.fill_modes = drm_helper_probe_single_connector_modes,
	.destroy = drm_connector_cleanup,
	.reset = drm_atomic_helper_connector_reset,
	.atomic_duplicate_state = drm_atomic_helper_connector_duplicate_state,
	.atomic_destroy_state = drm_atomic_helper_connector_destroy_state,
};

static enum drm_mode_status glanda_mode_valid(struct drm_simple_display_pipe *pipe,
					       const struct drm_display_mode *mode)
{
	return drm_mode_equal(&to_glanda(pipe->crtc.dev)->mode, mode) ? MODE_OK : MODE_BAD;
}

static int glanda_pipe_check(struct drm_simple_display_pipe *pipe,
			     struct drm_plane_state *plane_state,
			     struct drm_crtc_state *crtc_state)
{
	struct glanda_device *gdev = to_glanda(pipe->crtc.dev);
	struct drm_framebuffer *fb = plane_state->fb;
	struct drm_gem_dma_object *dma;

	if (READ_ONCE(gdev->scan_fault))
		return -EIO;
	if (!fb || fb->width != GLANDA_W || fb->height != GLANDA_H ||
	    fb->pitches[0] != GLANDA_PITCH || fb->offsets[0] ||
	    plane_state->src_x || plane_state->src_y)
		return -EINVAL;

	dma = drm_fb_dma_get_gem_obj(fb, 0);
	if (!dma || dma->base.import_attach || !glanda_valid_dma(dma->dma_addr))
		return -EINVAL;

	return 0;
}

static void glanda_send_flip(struct drm_crtc *crtc)
{
	unsigned long flags;

	spin_lock_irqsave(&crtc->dev->event_lock, flags);
	if (crtc->state->event) {
		drm_crtc_send_vblank_event(crtc, crtc->state->event);
		crtc->state->event = NULL;
	}
	spin_unlock_irqrestore(&crtc->dev->event_lock, flags);
}

static int glanda_present(struct glanda_device *gdev, struct drm_framebuffer *fb,
			  bool enable)
{
	struct drm_gem_dma_object *dma = drm_fb_dma_get_gem_obj(fb, 0);
	u32 active, base = lower_32_bits(dma->dma_addr);
	int ret;

	if (READ_ONCE(gdev->scan_fault))
		return -EIO;

	drm_framebuffer_get(fb);
	dma_wmb();
	glanda_write(gdev, GL_SCAN_BASE, base);
	if (enable)
		glanda_write(gdev, GL_SCAN_ENABLE, 1);

	/* The VGA/HDMI core latches at the end of blanking. The vblank IRQ
	 * occurs earlier, so completing a flip from that IRQ can be too early.
	 */
	ret = readl_poll_timeout(gdev->regs + GL_ACTIVE_BASE, active,
				 active == base && (glanda_read(gdev, GL_SCAN_STATUS) & 1),
				 200, 60000);
	if (ret) {
		WRITE_ONCE(gdev->scan_fault, true);
		gdev->pending_fb = fb;
		drm_err(&gdev->drm, "scanout did not latch framebuffer %08x\n", base);
		return ret;
	}

	if (gdev->scan_fb)
		drm_framebuffer_put(gdev->scan_fb);
	gdev->scan_fb = fb;
	return 0;
}

int glanda_scan_stop(struct glanda_device *gdev)
{
	u32 status;
	int ret;

	glanda_write(gdev, GL_SCAN_ENABLE, 0);
	ret = readl_poll_timeout(gdev->regs + GL_SCAN_STATUS, status,
				 !(status & 1), 200, 60000);
	if (ret) {
		WRITE_ONCE(gdev->scan_fault, true);
		drm_err(&gdev->drm, "scanout still active; retaining DMA framebuffers\n");
		return ret;
	}

	if (gdev->scan_fb) {
		drm_framebuffer_put(gdev->scan_fb);
		gdev->scan_fb = NULL;
	}
	if (gdev->pending_fb) {
		drm_framebuffer_put(gdev->pending_fb);
		gdev->pending_fb = NULL;
	}
	WRITE_ONCE(gdev->scan_fault, false);
	return 0;
}

static void glanda_pipe_enable(struct drm_simple_display_pipe *pipe,
			       struct drm_crtc_state *crtc_state,
			       struct drm_plane_state *plane_state)
{
	struct glanda_device *gdev = to_glanda(pipe->crtc.dev);

	if (!glanda_present(gdev, plane_state->fb, true))
		drm_crtc_vblank_on(&pipe->crtc);
	else
		glanda_scan_stop(gdev);
	glanda_send_flip(&pipe->crtc);
}

static void glanda_pipe_disable(struct drm_simple_display_pipe *pipe)
{
	struct glanda_device *gdev = to_glanda(pipe->crtc.dev);

	drm_crtc_vblank_off(&pipe->crtc);
	glanda_scan_stop(gdev);
	if (!pipe->crtc.state->active)
		glanda_send_flip(&pipe->crtc);
}

static void glanda_pipe_update(struct drm_simple_display_pipe *pipe,
			       struct drm_plane_state *old_plane_state)
{
	struct drm_crtc *crtc = &pipe->crtc;
	struct drm_framebuffer *fb = pipe->plane.state->fb;
	struct glanda_device *gdev = to_glanda(crtc->dev);
	bool vblank_ref;

	if (!crtc->state->active || drm_atomic_crtc_needs_modeset(crtc->state) || !fb)
		return;

	vblank_ref = drm_crtc_vblank_get(crtc) == 0;
	if (glanda_present(gdev, fb, false))
		glanda_scan_stop(gdev);
	glanda_send_flip(crtc);
	if (vblank_ref)
		drm_crtc_vblank_put(crtc);
}

static int glanda_enable_vblank(struct drm_simple_display_pipe *pipe)
{
	struct glanda_device *gdev = to_glanda(pipe->crtc.dev);
	unsigned long flags;

	spin_lock_irqsave(&gdev->irq_lock, flags);
	glanda_write(gdev, GL_PENDING, GL_IRQ_VBLANK);
	gdev->irq_mask |= GL_IRQ_VBLANK;
	glanda_write(gdev, GL_IRQ_ENABLE, gdev->irq_mask);
	spin_unlock_irqrestore(&gdev->irq_lock, flags);
	return 0;
}

static void glanda_disable_vblank(struct drm_simple_display_pipe *pipe)
{
	struct glanda_device *gdev = to_glanda(pipe->crtc.dev);
	unsigned long flags;

	spin_lock_irqsave(&gdev->irq_lock, flags);
	gdev->irq_mask &= ~GL_IRQ_VBLANK;
	glanda_write(gdev, GL_IRQ_ENABLE, gdev->irq_mask);
	spin_unlock_irqrestore(&gdev->irq_lock, flags);
}

static const struct drm_simple_display_pipe_funcs pipe_funcs = {
	.mode_valid = glanda_mode_valid,
	.check = glanda_pipe_check,
	.enable = glanda_pipe_enable,
	.disable = glanda_pipe_disable,
	.update = glanda_pipe_update,
	.enable_vblank = glanda_enable_vblank,
	.disable_vblank = glanda_disable_vblank,
};

static const struct drm_mode_config_funcs mode_config_funcs = {
	.fb_create = drm_gem_fb_create,
	.atomic_check = drm_atomic_helper_check,
	.atomic_commit = drm_atomic_helper_commit,
};

int glanda_kms_init(struct glanda_device *gdev, u32 pixel_clock_hz)
{
	static const u32 formats[] = { DRM_FORMAT_RGB565 };
	static const u64 modifiers[] = { DRM_FORMAT_MOD_LINEAR, DRM_FORMAT_MOD_INVALID };
	struct drm_device *drm = &gdev->drm;
	int ret;

	ret = drmm_mode_config_init(drm);
	if (ret)
		return ret;

	gdev->mode = fixed_mode;
	gdev->mode.clock = pixel_clock_hz / 1000;
	drm->mode_config.min_width = GLANDA_W;
	drm->mode_config.max_width = GLANDA_W;
	drm->mode_config.min_height = GLANDA_H;
	drm->mode_config.max_height = GLANDA_H;
	drm->mode_config.preferred_depth = 16;
	drm->mode_config.funcs = &mode_config_funcs;

	/* VGA and HDMI are hard-wired clones of one raster pipeline. */
	drm_connector_helper_add(&gdev->connector, &connector_helpers);
	ret = drm_connector_init(drm, &gdev->connector, &connector_funcs,
				 DRM_MODE_CONNECTOR_Unknown);
	if (ret)
		return ret;
	ret = drm_simple_display_pipe_init(drm, &gdev->pipe, &pipe_funcs, formats,
					   ARRAY_SIZE(formats), modifiers, &gdev->connector);
	if (ret)
		return ret;
	ret = drm_vblank_init(drm, 1);
	if (ret)
		return ret;
	drm_mode_config_reset(drm);
	return 0;
}
