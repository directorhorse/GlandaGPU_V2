// SPDX-License-Identifier: GPL-2.0-only
#include <linux/clk.h>
#include <linux/interrupt.h>
#include <linux/module.h>
#include <linux/of.h>
#include <linux/platform_device.h>
#include <drm/drm_atomic_helper.h>
#include <drm/drm_drv.h>
#include <drm/drm_fbdev_generic.h>
#include <drm/drm_gem_dma_helper.h>
#include <drm/drm_ioctl.h>
#include <drm/drm_vblank.h>

#include "glanda_drv.h"
#include "uapi/glanda_drm.h"

DEFINE_DRM_GEM_DMA_FOPS(glanda_fops);

static const struct drm_ioctl_desc glanda_ioctls[] = {
	DRM_IOCTL_DEF_DRV(GLANDA_CREATE, glanda_create_ioctl, DRM_RENDER_ALLOW),
	DRM_IOCTL_DEF_DRV(GLANDA_MMAP, glanda_mmap_ioctl, DRM_RENDER_ALLOW),
	DRM_IOCTL_DEF_DRV(GLANDA_SUBMIT, glanda_submit_ioctl, DRM_RENDER_ALLOW),
};

static const struct drm_driver glanda_driver = {
	.driver_features = DRIVER_GEM | DRIVER_MODESET | DRIVER_ATOMIC | DRIVER_RENDER,
	.fops = &glanda_fops,
	.ioctls = glanda_ioctls,
	.num_ioctls = ARRAY_SIZE(glanda_ioctls),
	.dumb_create = glanda_dumb_create,
	.name = "glanda-v2",
	.desc = "GlandaGPU V2 Zynq renderer and fixed scanout",
	/* libdrm 2.4.124 expects a non-empty DRM_IOCTL_VERSION date. */
	.date = "20261204",
	.major = 2,
	.minor = 0,
};

static irqreturn_t glanda_irq(int irq, void *arg)
{
	struct glanda_device *gdev = arg;
	u32 pending = glanda_read(gdev, GL_PENDING) & READ_ONCE(gdev->irq_mask);

	if (!(pending & GL_IRQ_VBLANK))
		return IRQ_NONE;
	glanda_write(gdev, GL_PENDING, GL_IRQ_VBLANK);
	drm_crtc_handle_vblank(&gdev->pipe.crtc);
	return IRQ_HANDLED;
}

static int glanda_probe(struct platform_device *pdev)
{
	struct device *dev = &pdev->dev;
	struct glanda_device *gdev;
	struct clk *clk;
	u32 pixel_clock_hz = 25200000;
	int ret;

	ret = dma_set_mask_and_coherent(dev, DMA_BIT_MASK(29));
	if (ret)
		return dev_err_probe(dev, ret, "cannot address the 512 MiB PS DDR aperture\n");

	gdev = devm_drm_dev_alloc(dev, &glanda_driver, struct glanda_device, drm);
	if (IS_ERR(gdev))
		return PTR_ERR(gdev);

	mutex_init(&gdev->render_lock);
	spin_lock_init(&gdev->irq_lock);

	clk = devm_clk_get_optional_enabled(dev, NULL);
	if (IS_ERR(clk))
		return dev_err_probe(dev, PTR_ERR(clk), "cannot enable PL clock\n");

	gdev->regs = devm_platform_ioremap_resource(pdev, 0);
	if (IS_ERR(gdev->regs))
		return PTR_ERR(gdev->regs);
	if (glanda_read(gdev, GL_ID) != 0x474c0003)
		return dev_err_probe(dev, -ENODEV, "unexpected GPU identification register\n");

	of_property_read_u32(dev->of_node, "clock-frequency", &pixel_clock_hz);
	if (pixel_clock_hz != 25000000 && pixel_clock_hz != 25200000)
		return dev_err_probe(dev, -EINVAL, "unsupported pixel clock\n");

	glanda_write(gdev, GL_IRQ_ENABLE, 0);
	ret = glanda_scan_stop(gdev);
	if (ret)
		return ret;
	glanda_write(gdev, GL_PENDING, 0x1f);

	ret = glanda_kms_init(gdev, pixel_clock_hz);
	if (ret)
		return ret;

	gdev->irq = platform_get_irq(pdev, 0);
	if (gdev->irq < 0)
		return gdev->irq;
	ret = devm_request_irq(dev, gdev->irq, glanda_irq, 0, dev_name(dev), gdev);
	if (ret)
		return dev_err_probe(dev, ret, "cannot register vblank interrupt\n");

	platform_set_drvdata(pdev, gdev);
	ret = drm_dev_register(&gdev->drm, 0);
	if (ret)
		return ret;

	drm_fbdev_generic_setup(&gdev->drm, 16);
	return 0;
}

static void glanda_remove(struct platform_device *pdev)
{
	struct glanda_device *gdev = platform_get_drvdata(pdev);

	drm_dev_unplug(&gdev->drm);
	drm_atomic_helper_shutdown(&gdev->drm);
	glanda_write(gdev, GL_IRQ_ENABLE, 0);
	synchronize_irq(gdev->irq);
	glanda_scan_stop(gdev);
	glanda_render_quiesce(gdev);
}

static const struct of_device_id glanda_of_match[] = {
	{ .compatible = "glanda,zedboard-gpu-rgb565" },
	{ }
};
MODULE_DEVICE_TABLE(of, glanda_of_match);

static struct platform_driver glanda_platform_driver = {
	.probe = glanda_probe,
	.remove_new = glanda_remove,
	.driver = {
		.name = "glanda-drm-v2",
		.of_match_table = glanda_of_match,
	},
};
module_platform_driver(glanda_platform_driver);

MODULE_DESCRIPTION("GlandaGPU V2 GEM and atomic KMS driver");
MODULE_LICENSE("GPL");
