// SPDX-License-Identifier: GPL-2.0-only
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <unistd.h>

#include <drm/drm_fourcc.h>
#include <drm/drm_mode.h>

#include "uapi/glanda_drm.h"

#define WIDTH 640
#define HEIGHT 480
#define PITCH (WIDTH * 2)

static void require(int condition, const char *message)
{
	if (!condition) {
		fprintf(stderr, "%s\n", message);
		exit(EXIT_FAILURE);
	}
}

static void call(int fd, unsigned long request, void *arg, const char *name)
{
	if (ioctl(fd, request, arg) < 0) {
		perror(name);
		exit(EXIT_FAILURE);
	}
}

static void draw(int fd, uint32_t handle, uint32_t op, uint32_t color,
		 uint32_t x0, uint32_t y0, uint32_t x1, uint32_t y1)
{
	struct drm_glanda_submit submit = {
		.handle = handle, .op = op, .color = color,
		.x0 = x0, .y0 = y0, .x1 = x1, .y1 = y1,
	};

	call(fd, DRM_IOCTL_GLANDA_SUBMIT, &submit, "GEM submit");
}

static void verify_buffer(int fd, uint32_t handle, uint64_t size, uint16_t background)
{
	struct drm_glanda_mmap map = { .handle = handle };
	uint16_t *pixels;

	draw(fd, handle, GLANDA_OP_CLEAR, background, 0, 0, 0, 0);
	draw(fd, handle, GLANDA_OP_RECT, 0xfea4, 80, 100, 250, 140);
	draw(fd, handle, GLANDA_OP_LINE, 0xfb5f, 345, 65, 550, 330);
	call(fd, DRM_IOCTL_GLANDA_MMAP, &map, "GEM map offset");
	pixels = mmap(NULL, size, PROT_READ, MAP_SHARED, fd, map.offset);
	if (pixels == MAP_FAILED) {
		perror("GEM mmap");
		exit(EXIT_FAILURE);
	}
	require(pixels[0] == background, "CLEAR pixel mismatch");
	require(pixels[120 * WIDTH + 95] == 0xfea4, "RECT pixel mismatch");
	require(pixels[65 * WIDTH + 345] == 0xfb5f, "LINE pixel mismatch");
	munmap(pixels, size);
}

static void test_render(const char *path)
{
	struct drm_glanda_create create = { 0 };
	struct drm_gem_close close_handle;
	struct drm_glanda_submit bad = { .handle = UINT32_MAX, .op = GLANDA_OP_CLEAR };
	int fd = open(path, O_RDWR | O_CLOEXEC);

	if (fd < 0) {
		perror(path);
		exit(EXIT_FAILURE);
	}
	call(fd, DRM_IOCTL_GLANDA_CREATE, &create, "render-node GEM create");
	require(create.pitch == PITCH && create.size >= PITCH * HEIGHT,
		"Unexpected render buffer layout");
	verify_buffer(fd, create.handle, create.size, 0x0110);
	require(ioctl(fd, DRM_IOCTL_GLANDA_SUBMIT, &bad) == -1 && errno == ENOENT,
		"Invalid GEM handle was not rejected");
	bad.handle = create.handle;
	bad.x0 = 1024;
	require(ioctl(fd, DRM_IOCTL_GLANDA_SUBMIT, &bad) == -1 && errno == EINVAL,
		"Invalid GPU coordinate was not rejected");
	bad.x0 = 0;
	bad.color = 0x10000;
	require(ioctl(fd, DRM_IOCTL_GLANDA_SUBMIT, &bad) == -1 && errno == EINVAL,
		"Out-of-range RGB565 color was accepted");
	close_handle = (struct drm_gem_close){ .handle = create.handle };
	call(fd, DRM_IOCTL_GEM_CLOSE, &close_handle, "GEM close");
	close(fd);
	puts("PASS render-node GEM allocation, mmap, CLEAR, RECT, LINE and invalid input");
}

static uint32_t test_framebuffer(int fd, uint16_t background)
{
	struct drm_mode_create_dumb dumb = { .width = WIDTH, .height = HEIGHT, .bpp = 16 };
	struct drm_mode_fb_cmd2 fb = {
		.width = WIDTH, .height = HEIGHT, .pixel_format = DRM_FORMAT_RGB565,
	};
	struct drm_gem_close close_handle;

	call(fd, DRM_IOCTL_MODE_CREATE_DUMB, &dumb, "KMS create dumb");
	require(dumb.pitch == PITCH && dumb.size >= PITCH * HEIGHT,
		"Unexpected dumb buffer layout");
	verify_buffer(fd, dumb.handle, dumb.size, background);

	fb.handles[0] = dumb.handle;
	fb.pitches[0] = dumb.pitch;
	call(fd, DRM_IOCTL_MODE_ADDFB2, &fb, "KMS AddFB2");
	close_handle = (struct drm_gem_close){ .handle = dumb.handle };
	call(fd, DRM_IOCTL_GEM_CLOSE, &close_handle, "GEM close");
	return fb.fb_id;
}

static uint32_t primary_plane(int fd)
{
	struct drm_set_client_cap cap = { .capability = DRM_CLIENT_CAP_ATOMIC, .value = 1 };
	struct drm_mode_get_plane_res planes = { 0 };
	uint32_t id;

	call(fd, DRM_IOCTL_SET_CLIENT_CAP, &cap, "KMS enable atomic client capability");
	call(fd, DRM_IOCTL_MODE_GETPLANERESOURCES, &planes, "KMS query plane count");
	require(planes.count_planes == 1, "Expected one primary plane");
	planes.plane_id_ptr = (uintptr_t)&id;
	call(fd, DRM_IOCTL_MODE_GETPLANERESOURCES, &planes, "KMS query primary plane");
	return id;
}

static uint32_t find_fb_property(int fd, uint32_t plane)
{
	struct drm_mode_obj_get_properties query = { .obj_id = plane, .obj_type = DRM_MODE_OBJECT_PLANE };
	uint32_t ids[32];
	uint64_t values[32];
	unsigned int i;

	call(fd, DRM_IOCTL_MODE_OBJ_GETPROPERTIES, &query, "KMS query plane property count");
	require(query.count_props <= sizeof(ids) / sizeof(ids[0]), "Too many plane properties");
	query.props_ptr = (uintptr_t)ids;
	query.prop_values_ptr = (uintptr_t)values;
	call(fd, DRM_IOCTL_MODE_OBJ_GETPROPERTIES, &query, "KMS query plane properties");
	for (i = 0; i < query.count_props; i++) {
		struct drm_mode_get_property property = { .prop_id = ids[i] };

		call(fd, DRM_IOCTL_MODE_GETPROPERTY, &property, "KMS read property name");
		if (strcmp(property.name, "FB_ID") == 0)
			return ids[i];
	}
	require(0, "Primary plane missing FB_ID");
	return 0;
}

static void test_atomic_flip(int fd, uint32_t fb, uint32_t crtc_id)
{
	uint32_t plane = primary_plane(fd);
	uint32_t prop = find_fb_property(fd, plane);
	uint32_t count = 1;
	uint64_t value = fb;
	struct drm_mode_atomic atomic = {
		.flags = DRM_MODE_ATOMIC_TEST_ONLY,
		.count_objs = 1,
		.objs_ptr = (uintptr_t)&plane,
		.count_props_ptr = (uintptr_t)&count,
		.props_ptr = (uintptr_t)&prop,
		.prop_values_ptr = (uintptr_t)&value,
		.user_data = 44,
	};
	struct drm_mode_crtc crtc = { .crtc_id = crtc_id };
	struct pollfd waiter = { .fd = fd, .events = POLLIN };
	struct drm_event_vblank event;

	call(fd, DRM_IOCTL_MODE_ATOMIC, &atomic, "KMS atomic test-only");
	call(fd, DRM_IOCTL_MODE_GETCRTC, &crtc, "KMS verify test-only");
	require(crtc.fb_id != fb, "Atomic test-only changed the visible framebuffer");
	atomic.flags = DRM_MODE_ATOMIC_NONBLOCK | DRM_MODE_PAGE_FLIP_EVENT;
	call(fd, DRM_IOCTL_MODE_ATOMIC, &atomic, "KMS atomic page flip");
	require(poll(&waiter, 1, 2000) == 1 && (waiter.revents & POLLIN),
		"Timed out waiting for atomic DRM page-flip event");
	require(read(fd, &event, sizeof(event)) == sizeof(event) &&
		event.base.type == DRM_EVENT_FLIP_COMPLETE && event.user_data == atomic.user_data,
		"Unexpected atomic DRM page-flip event");
	crtc = (struct drm_mode_crtc){ .crtc_id = crtc_id };
	call(fd, DRM_IOCTL_MODE_GETCRTC, &crtc, "KMS verify atomic active framebuffer");
	require(crtc.fb_id == fb, "Atomic commit did not switch framebuffers");
	printf("PASS KMS atomic test-only and nonblocking page flip, vblank sequence %u\n",
	       event.sequence);
}


static void test_kms(const char *path)
{
	struct drm_mode_card_res res = { 0 };
	struct drm_mode_get_connector connector = { 0 };
	struct drm_mode_modeinfo modes[1];
	struct drm_mode_crtc crtc = { 0 };
	struct drm_mode_crtc_page_flip flip = { .flags = DRM_MODE_PAGE_FLIP_EVENT, .user_data = 43 };
	struct drm_event_vblank event;
	uint32_t crtc_id, connector_id, fb[2];
	int fd = open(path, O_RDWR | O_CLOEXEC);
	struct pollfd waiter = { .fd = fd, .events = POLLIN };

	if (fd < 0) {
		perror(path);
		exit(EXIT_FAILURE);
	}
	call(fd, DRM_IOCTL_MODE_GETRESOURCES, &res, "KMS query resource count");
	require(res.count_crtcs == 1 && res.count_connectors == 1,
		"Expected exactly one CRTC and one mirrored connector");
	res.crtc_id_ptr = (uintptr_t)&crtc_id;
	res.connector_id_ptr = (uintptr_t)&connector_id;
	res.count_fbs = 0;
	res.count_encoders = 0;
	call(fd, DRM_IOCTL_MODE_GETRESOURCES, &res, "KMS query resource IDs");

	connector.connector_id = connector_id;
	/* Probe once with count_modes=0, then supply storage. */
	call(fd, DRM_IOCTL_MODE_GETCONNECTOR, &connector, "KMS probe connector");
	require(connector.count_modes == 1, "Expected exactly one fixed mode");
	connector.modes_ptr = (uintptr_t)modes;
	connector.count_props = 0;
	connector.count_encoders = 0;
	call(fd, DRM_IOCTL_MODE_GETCONNECTOR, &connector, "KMS query fixed mode");
	require(modes[0].hdisplay == WIDTH && modes[0].vdisplay == HEIGHT,
		"Expected 640x480 mode");

	fb[0] = test_framebuffer(fd, 0x0110);
	fb[1] = test_framebuffer(fd, 0x1916);
	crtc.set_connectors_ptr = (uintptr_t)&connector_id;
	crtc.count_connectors = 1;
	crtc.crtc_id = crtc_id;
	crtc.fb_id = fb[0];
	crtc.mode_valid = 1;
	crtc.mode = modes[0];
	call(fd, DRM_IOCTL_MODE_SETCRTC, &crtc, "KMS modeset");
	flip.crtc_id = crtc_id;
	flip.fb_id = fb[1];
	call(fd, DRM_IOCTL_MODE_PAGE_FLIP, &flip, "KMS page flip");
	require(poll(&waiter, 1, 2000) == 1 && (waiter.revents & POLLIN),
		"Timed out waiting for DRM page-flip event");
	require(read(fd, &event, sizeof(event)) == sizeof(event) &&
		event.base.type == DRM_EVENT_FLIP_COMPLETE && event.user_data == flip.user_data &&
		event.sequence > 0, "Unexpected DRM page-flip event");
	crtc = (struct drm_mode_crtc){ .crtc_id = crtc_id };
	call(fd, DRM_IOCTL_MODE_GETCRTC, &crtc, "KMS verify active framebuffer");
	require(crtc.fb_id == fb[1], "CRTC did not switch framebuffers");
	printf("PASS KMS modeset, GEM scanout, page flip and vblank sequence %u\n",
	       event.sequence);

	test_atomic_flip(fd, fb[0], crtc_id);

	/* Leave the test image visible briefly, then release both buffers. */
	sleep(3);
	crtc = (struct drm_mode_crtc){ .crtc_id = crtc_id };
	call(fd, DRM_IOCTL_MODE_SETCRTC, &crtc, "KMS disable CRTC");
	call(fd, DRM_IOCTL_MODE_RMFB, &fb[1], "KMS remove framebuffer 1");
	call(fd, DRM_IOCTL_MODE_RMFB, &fb[0], "KMS remove framebuffer 0");
	close(fd);
}

int main(int argc, char **argv)
{
	if (argc > 3) {
		fprintf(stderr, "Usage: %s [card-node [render-node]]\n", argv[0]);
		return EXIT_FAILURE;
	}
	test_render(argc > 2 ? argv[2] : "/dev/dri/renderD128");
	test_kms(argc > 1 ? argv[1] : "/dev/dri/card0");
	return EXIT_SUCCESS;
}
