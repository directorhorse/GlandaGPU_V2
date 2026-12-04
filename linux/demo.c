#define _POSIX_C_SOURCE 200809L
#include <fcntl.h>
#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>

enum {
    STATUS=0x000, CMD=0x004, COORD0=0x008, COORD1=0x00c, COLOR=0x010,
    PENDING=0x014, RENDER_BASE=0x01c, VERSION=0x020, SCAN_CONTROL=0x100,
    SCAN_BASE=0x104, ACTIVE_BASE=0x108, SCAN_STATUS=0x10c, FRAME_SEQ=0x110,
};
static const uint32_t frame0 = 0x1f000000, frame1 = 0x1f100000;
static volatile uint32_t *regs;

static void wait_reg(unsigned offset, uint32_t mask, uint32_t expected)
{
    const struct timespec delay = { .tv_nsec = 1000000 };
    struct timespec start, now;

    clock_gettime(CLOCK_MONOTONIC, &start);
    do {
        if ((regs[offset / 4] & mask) == expected)
            return;
        nanosleep(&delay, NULL);
        clock_gettime(CLOCK_MONOTONIC, &now);
    } while ((now.tv_sec - start.tv_sec) * 1000000000LL +
             now.tv_nsec - start.tv_nsec < 5000000000LL);

    fprintf(stderr, "Timeout at register 0x%x, IRQ status=%08" PRIx32 "\n",
            offset, regs[PENDING / 4]);
    exit(EXIT_FAILURE);
}

static uint32_t xy(unsigned x, unsigned y)
{
    return (y << 16) | x;
}

static void draw(unsigned command, uint32_t first, uint32_t second, uint32_t rgb)
{
    wait_reg(STATUS, 1, 0);
    regs[PENDING / 4] = 0x05;
    regs[COORD0 / 4] = first;
    regs[COORD1 / 4] = second;
    regs[COLOR / 4] = rgb;
    regs[CMD / 4] = 0x10 | command;
    wait_reg(PENDING, 1, 1);
    if (regs[PENDING / 4] & 4) {
        fputs("GPU framebuffer write received an AXI error\n", stderr);
        exit(EXIT_FAILURE);
    }
}

static void present(uint32_t base)
{
    uint32_t seq;

    regs[SCAN_BASE / 4] = base;
    regs[SCAN_CONTROL / 4] = 1;
    wait_reg(ACTIVE_BASE, UINT32_MAX, base);
    wait_reg(SCAN_STATUS, 1, 1);
    seq = regs[FRAME_SEQ / 4];
    wait_reg(FRAME_SEQ, 1, (seq + 1) & 1);
    if (regs[PENDING / 4] & 0x18) {
        fprintf(stderr, "Scanout error or underflow: 0x%08" PRIx32 "\n", regs[PENDING / 4]);
        exit(EXIT_FAILURE);
    }
    printf("Scanning frame 0x%08" PRIx32 "\n", base);
}

int main(void)
{
    int fd = open("/dev/mem", O_RDWR | O_SYNC);
    if (fd < 0) {
        perror("open /dev/mem");
        return EXIT_FAILURE;
    }
    regs = mmap(NULL, 4096, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0x43c00000);
    close(fd);
    if (regs == MAP_FAILED) {
        perror("mmap GPU registers");
        return EXIT_FAILURE;
    }
    if (regs[VERSION / 4] != 0x474c0003) {
        fputs("GlandaGPU V2 not found at 0x43c00000\n", stderr);
        return EXIT_FAILURE;
    }

    regs[SCAN_CONTROL / 4] = 0;
    wait_reg(SCAN_STATUS, 1, 0);
    regs[PENDING / 4] = 0x1f;
    regs[RENDER_BASE / 4] = frame0;
    draw(1, 0, 0, 0x1086);
    draw(2, xy(80, 60), xy(160, 140), 0xf904);
    draw(2, xy(245, 165), xy(150, 135), 0x27e4);
    draw(3, xy(50, 420), xy(580, 40), 0xffff);
    present(frame0);

    regs[RENDER_BASE / 4] = frame1;
    draw(1, 0, 0, 0x1108);
    draw(2, xy(400, 230), xy(160, 140), 0xffe0);
    draw(3, xy(40, 40), xy(600, 420), 0xfc1f);
    present(frame1);

    if (munmap((void *)regs, 4096) != 0) {
        perror("munmap");
        return EXIT_FAILURE;
    }
    return EXIT_SUCCESS;
}
