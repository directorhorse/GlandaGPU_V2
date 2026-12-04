# GlandaGPU V2 的 Linux DRM 驱动

驱动将绘图和扫描输出分开实现，通过一个 DRM 设备共享同一批 PS DDR 缓冲区。

| 源文件 | 职责 |
| --- | --- |
| glanda_drv.c | 绑定设备树、映射 AXI-Lite 寄存器、注册 DRM 节点及 VBlank IRQ |
| glanda_gem.c | 通过 GEM DMA helper 分配连续 DMA 缓冲区，管理 handle 和 mmap，提交绘图命令 |
| glanda_kms.c | 注册 atomic KMS 管线，管理显示模式、primary plane、扫描地址、VBlank 和换帧事件 |
| uapi/glanda_drm.h | 用户态渲染 ioctl ABI |
| smoke.c | 使用 DRM ioctl 验证 GEM、渲染和 KMS，无 libdrm 依赖 |

## 显示和渲染接口

- 通常在 /dev/dri/card0 设置模式和换帧。设置模式的进程需要取得 DRM master 权限。
- 通常在 /dev/dri/renderD128 执行 CREATE、MMAP 和 SUBMIT。主设备节点也支持这些命令。要在一个进程里直接把画好的 GEM 对象交给 KMS，可在同一个 card fd 上创建缓冲区、绘图、调用 ADDFB2 并提交显示。GEM handle 的作用域是打开的 DRM 文件，同一个数字在另一个单独打开的 fd 上没有相同含义。驱动目前未实现外部 dma-buf 导入。
- SUBMIT 为同步 ioctl。CLEAR 填满画面，RECT 使用起点及宽高，LINE 使用起点及终点。坐标字段可表示 0 至 1023，硬件裁剪到可见范围。颜色为 16 位 RGB565。需要双缓冲时，在非扫描的缓冲区完成绘图，再交给 KMS。
- 当前硬件支持一条扫描管线和一个线性的 RGB565 primary plane，分辨率 640×480，步长 1280 字节，帧数据 614400 字节。VGA 和 HDMI 固定镜像同一帧，KMS 只显示一个 Unknown-1 connector。没有 EDID、独立输出或 HDMI 音频功能。
- 设备自行选择 GEM 缓冲区的 DDR 地址。旧 /dev/mem demo 使用的 0x1f000000 保留区对 DRM 驱动不是必需的。驱动加载后请用 DRM 测试工具访问 GPU；旧 demo 会直接重写同一组控制寄存器。

## 交叉编译

需要与板上内核匹配且已完整构建的内核树和交叉工具链。以本项目现有的 Buildroot 6.6.70-xilinx 内核为例，在 GlandaGPU_V2 根目录执行以下命令。若内核树和项目位于不同 WSL 发行版，可将 build/drm 的源码阶段放在两边都能看到的目录，再从内核所在发行版运行 make。

~~~sh
BR=/home/directorhorse/zedboard-buildroot
KDIR="$BR/output/build/linux-custom"
HOSTBIN="$BR/output/host/bin"
OUT="$PWD/build/drm"
mkdir -p "$OUT"
cp -r linux/drm/. "$OUT/"
make -C "$KDIR" M="$OUT" ARCH=arm CROSS_COMPILE="$HOSTBIN/arm-linux-" W=1 modules
"$HOSTBIN/arm-linux-strip" --strip-debug "$OUT/glanda_v2_drm.ko"
"$HOSTBIN/arm-linux-gcc" -Os -Wall -Wextra -Werror -D_FILE_OFFSET_BITS=64 -Wl,-s \
    "$OUT/smoke.c" -o "$OUT/glanda-smoke"
"$HOSTBIN/dtc" -@ -Wno-avoid_unnecessary_addr_size -Wno-interrupts_property \
    -I dts -O dtb "$OUT/glanda-drm.dts" -o "$OUT/glanda-drm.dtbo"
~~~

样例 overlay 适配 ZedBoard 现有设备树的 /axi 总线，继承其 GIC interrupt-parent。对应 PL 设计必须把 GPU 寄存器映射在 0x43c00000、将中断接到 IRQ_F2P[0]，并使 PS DDR 的两个 HP 通道可用。RGB565 双输出 bitstream 的硬件 ID 为 0x474c0003，像素时钟为 25200000 Hz。当前启动配置通过 clk_ignore_unused 保留 PL 时钟。若生产设备树为该节点提供 clocks，驱动会在 probe 时启用它。

## 启动时加载与 fbcon

SD 镜像内核启用 FB、DRM_FBDEV_EMULATION 和 FRAMEBUFFER_CONSOLE。驱动注册后用 DRM fbdev helper 创建 RGB565 控制台帧缓冲。Buildroot 把驱动、测试程序和 modetest 安装到根分区，在启动时加载模块并打开 tty1。详见 [SD 镜像构建](../buildroot/README.md)。

## 在板上临时加载和验证

先以匹配的 bitstream 启动，然后将模块、overlay 和测试程序放到板上的 /tmp。当前 Buildroot 内核已启用 DRM、GEM DMA、CMA 和设备树 configfs overlay。串口登录 root 后执行：

~~~sh
grep -q ' /sys/kernel/config configfs ' /proc/mounts ||
    mount -t configfs configfs /sys/kernel/config
insmod /tmp/glanda_v2_drm.ko
overlay=/sys/kernel/config/device-tree/overlays/glanda-v2
mkdir "$overlay"
cat /tmp/glanda-drm.dtbo > "$overlay/dtbo"
ls -l /dev/dri
chmod +x /tmp/glanda-smoke
/tmp/glanda-smoke
~~~

测试程序读取三种绘图操作写入的像素，验证无效输入被拒绝，再测试模式设置、普通换帧、atomic test-only 和非阻塞 atomic 换帧。图案显示约三秒，随后程序关闭扫描输出并释放两个帧缓冲。节点编号不同时，可用 /tmp/glanda-smoke /dev/dri/cardN /dev/dri/renderDN 传入实际节点。

需要卸载时，先退出所有使用设备的进程，再执行 rmmod glanda_v2_drm。当前板载内核在删除运行时 overlay 时会报告 OF 节点引用计数警告，在未插入 DRM 模块时也能复现。临时测试可保留 overlay，重启后它会消失。

该验证流程只使用运行时 overlay 和 /tmp。若要开机自动注册，把 overlay 合并进实际启动的 DTB，并在对应版本的 Buildroot 镜像中安装及加载模块。例如可在主机上用 fdtoverlay -i system.dtb -o system-glanda-drm.dtb glanda-drm.dtbo 生成启动用 DTB。bitstream 仍由 BOOT.BIN 的启动流程加载。

在 RGB565 镜像中，glanda-smoke 和 modetest 已安装到 /usr/bin，可通过 COM8 运行。测试程序会短暂接管显示，退出后可切回 tty1。
