# GlandaGPU V2 · ZedBoard

从同级 GlandaGPU_verilog 的 Verilog 实现移植，基线提交为 **1b5f75e55e9fbf6a92021e3912b19179ad129e8f**。保留清屏、矩形填充和 Bresenham 直线，帧缓存统一使用 RGB565；修改了零宽或零高矩形的语义，它现在不写像素。越界矩形使用完整坐标裁剪。

```text
Linux / 裸机代码
  │ PS M_AXI_GP0
  ▼
AXI4-Lite 控制寄存器（0x43c00000）
  │                    │
  ▼                    ▼
绘图引擎               独立扫描输出 ──→ ZedBoard VGA / HDMI
  │ AXI4 写 · HP0       ▲ AXI4 突发读 · HP1
  └────────→ PS DDR 帧缓存 ─────────┘
```

- 绘图引擎可在 AXI 背压时暂停，绘图完成状态等待最后一个写响应。DDR 写端对每个像素使用一次带字节选通的对齐写入。
- 扫描模块每次读 16 个 32 位字，只在 PL 中缓存两条扫描线；完整帧在 PS DDR。数据未及时到达时对应行输出黑色并记录欠载。显示地址和使能每帧生效，可以配合双缓冲避免撕裂。
- 固定 640×480，800×525 总时序，100.8 MHz 逻辑时钟每四拍产生一个像素，像素率 25.2 MHz，刷新率 60 Hz。VGA 输出为 RGB 4:4:4、负极性同步。
- 帧格式是小端的 16 位像素，位 [15:11] 为 R、[10:5] 为 G、[4:0] 为 B。步长 1280 字节，一帧 614400 字节。两个端口均基于非一致性 AXI HP 访问物理地址。
- 这一版提供独立的渲染和显示模块、可切换帧缓存地址以及完成/VBlank 中断；Linux 可通过 [DRM 驱动](linux/drm/README.md) 使用 GEM 渲染和 KMS 显示，原有寄存器调试程序仍可单独使用。

## VGA 和 HDMI 双输出

两个接口镜像同一帧，使用同一组 640×480 行场时序和 DDR 读端，不增加第二路 DDR 扫描。视频总线从 DDR 读取 RGB565 帧。VGA DAC 每通道输出最高 4 位，HDMI 打包器将扩展到 RGB888 的像素转成 ADV7511 并口所需的 BT.601 YCbCr 4:2:2，同一对像素共享平均色度。ADV7511 再输出 RGB HDMI。像素时钟是 25.2 MHz，时序为 800×525、60 Hz。

PL 的开漏 I²C 初始化器负责设置板载 ADV7511（7 位地址 0x39），收到 HPD 中断后重配。0x43c00114 的 bit0 表示整套初始化写入均获 ACK，bit1 表示正在从无应答或总线超时恢复。该状态表示发射器可配置，显示器端是否锁定需要观察画面。本版固定 640×480，没有音频或分辨率协商功能。

- VGA 和 HDMI 可同时连接。运行原有 glanda-demo，即可在透传到这两路输出的帧缓存中绘图和换帧。
- 双输出构建在 Vivado 中同时使用 zedboard/vga.xdc 和 zedboard/hdmi.xdc，时钟向导用 Zynq 的 100 MHz FCLK 产生 100.8 MHz 逻辑时钟，HDMI 转发时钟的边沿相对数据留出一个逻辑时钟周期。
- make test 另外验证 HDMI 的色度排列、同步与消隐、开漏 I²C 的 ACK/NACK 重试和 HPD 重配，并核对同一帧的 VGA 和 HDMI 像素时序。

- 本次双输出构建的 bitstream、XSA 和时序报告位于 build/hdmi/hw。独立的双输出 SD 镜像位于 build/hdmi/sd/glanda-vga-hdmi.img。
- ZedBoard 实板已通过 JTAG 加载双输出 bitstream。COM8 显示 ADV7511 初始化状态为 0x1、两个帧缓冲切换成功，用户确认 HDMI 显示器看到了彩色图形。VGA 与 HDMI 的同帧输出已在仿真中对照，实板尚未同时连接两台显示器。
- 早期 RGB444 双输出 SD 镜像和下文的原始 VGA 镜像属于历史构建。RGB565 版使用单独的启动镜像。

资料：[Analog Devices ZedBoard HDMI 参考设计](https://developer.analog.com/docs/system-level/solutions/reference-designs/adv7511/quickstart/zed.html)、[Digilent ZedBoard 引脚约束](https://github.com/Digilent/digilent-xdc/blob/master/Zedboard-Master.xdc)。

## RGB565 Linux 与 HDMI 终端

新版 SD 镜像包含 RGB565 双输出 bitstream、带 GPU 节点的设备树、libdrm、modetest 和支持 fbcon 的内核。启动时自动加载 GlandaGPU DRM 模块，再在 HDMI/VGA 的 tty1 与 J14 串口上分别启动登录提示。镜像的生成方式见 [Buildroot 与 SD 镜像](linux/buildroot/README.md)。

## 验证与构建

在 Ubuntu 24.04 项目目录运行：

```sh
make check   # Verilog-2005 编译
make test    # AXI 和 DDR 行为仿真，包含清屏全帧、裁剪、直线和 VGA 换帧
```

硬件构建使用 Vivado 2025.1。Windows 版 Vivado 从本地磁盘运行，从 WSL 项目复制 rtl 和 zedboard 到本地构建目录后执行：

```powershell
& 'E:\Programs\Coding\Xilinx\2025.1\Vivado\bin\vivado.bat' -mode batch -source .\zedboard\build.tcl -tclargs 'C:/Users/12107/Documents/Code/zedboard/board-repo' 'hw'
```

第一个参数是包含 Digilent ZedBoard 板卡文件的板库目录。脚本创建 Zynq Block Design、指定 GP0/HP0/HP1 地址空间、使用板载 VGA 引脚，并在时序满足条件后导出 bitstream、XSA 和时序/资源报告。生成的 ps7_init.tcl 可由 XSA 解包取得。

### JTAG 实板自检

断电后将 JP7～JP11 全设为 GND，再上电，并连接 J17。将 glanda_zed.bit 和与之配套的 ps7_init.tcl 放在同一个本地目录，用 Vitis XSCT 运行：

```powershell
& 'E:\Programs\Coding\Xilinx\2025.1\Vitis\bin\xsct.bat' .\zedboard\smoke-jtag.tcl 'C:/path/to/hw'
```

该脚本初始化 PS，临时加载 bitstream，并用 JTAG 访问 PS 地址空间。它验证 GPU 寄存器、HP0 写入 DDR 的像素、HP1 扫描状态和 VBlank/换帧。连接 VGA 显示器时，最后一帧应显示深蓝背景和青绿色矩形。该脚本需要实时检测的 DDR 地址，仅在从 JTAG 启动的板上运行。

### 通过寄存器调试

先让启动流程应用 **本工程 XSA 的 PS 初始化配置**并加载 **配套 bitstream**。原来的 SD 镜像来自只有 PS 的硬件工程，需要换成使用新 XSA 初始化并加载 PL 的启动流程，才能访问这套 GPU。对于 SD 启动，可以用基于新 XSA 生成的 Zynq FSBL、glanda_zed.bit 和可启动 SD 的 U-Boot ELF 重新生成 BOOT.BIN。Linux 调试启动时加入参数 clk_ignore_unused，以保留尚无内核驱动接管的 PL 时钟。

用板子现有的 Linux DTB 为输入，在 WSL 生成保留 DDR 的版本，并替换这次启动实际传给 Linux 的 DTB：

```sh
mkdir -p build
dtc -@ -Wno-avoid_unnecessary_addr_size -I dts -O dtb -o build/glanda-reserved.dtbo linux/glanda-reserved.dts
fdtoverlay -i /path/to/stock/system.dtb -o build/system-glanda.dtb build/glanda-reserved.dtbo
fdtget -t x build/system-glanda.dtb /reserved-memory/framebuffer@1f000000 reg
# 预期：1f000000 200000
```

两个测试缓冲区分别位于 0x1f000000 和 0x1f100000，均处在 2 MiB 的 no-map 保留区。demo 只 mmap GPU 的 MMIO 寄存器，像素由渲染模块写入 DDR。使用 root 执行程序，内核需允许 /dev/mem 访问 MMIO。

```sh
arm-linux-gnueabihf-gcc -std=c11 -O2 -Wall -Wextra -static linux/demo.c -o build/glanda-demo
# 将 glanda-demo 复制到板子后执行：
./glanda-demo
```

原有 demo 通过 /dev/mem 独占控制寄存器和静态保留区。使用 [DRM 驱动](linux/drm/README.md) 时，帧缓冲由 GEM 动态分配，请使用 DRM 测试程序。

## 历史 VGA-only SD 启动镜像

历史镜像为 build/sd/glanda-sdcard.img，其中的 demo 与旧 RGB444 bitstream 配套使用。它以此前的 Buildroot SD 镜像为底本，保留 ext4 根分区，更新 FAT32 中的 BOOT.BIN、设备树和 extlinux 配置，并放入 ARM 版 glanda-demo。BOOT.BIN 包含由本工程 XSA 编译的 Zynq FSBL、PL bitstream 及现有 U-Boot ELF。build/sd/SHA256SUMS 提供完整镜像校验值。

1. 将镜像作为整卡镜像写入专用 SD 卡。ZedBoard 断电时插卡，JP9、JP10 跳到 3V3，JP7、JP8、JP11 跳到 GND。
2. 接板载 VGA 显示器。打开 J14 对应的 COM8，设为 115200、8N1、无流控，然后上电。
3. 用现有 Buildroot root 账户登录，再执行：

```sh
mkdir -p /mnt/glanda-boot
mount -t vfat -o ro /dev/mmcblk0p1 /mnt/glanda-boot
cp /mnt/glanda-boot/glanda-demo /tmp/glanda-demo
chmod +x /tmp/glanda-demo
/tmp/glanda-demo
```

正常情况下程序会打印两次 Scanning frame，VGA 显示通过 DDR 双缓冲绘制的图形。已在 ZedBoard 上验证 SD 冷启动、COM8 登录与双缓冲演示，实板日志见 build/sd/glanda-sd-cold-boot.log。显示器端的实际 VGA 画面尚未观察。

若需要重新打包，先用 zedboard/fsbl.tcl 生成 FSBL，使用 zedboard/sd-boot.bif 调用 Bootgen，再用 zedboard/pack-sd.sh 将 BOOT.BIN、保留内存的 DTB 和 demo 写入原 SD 镜像的副本。BIF 中三个输入文件应放在同一目录。

## 初始 VGA 版构建记录

- Icarus Verilog 全链路测试通过，包括 AXI4-Lite 写通道独立握手和 WSTRB、DDR 清屏像素、裁剪、反向直线、VGA 的行读和跨帧换页。
- Vivado 2025.1 完成 XC7Z020 综合、布线与 bitstream 导出。内部约束时序的 WNS +0.921 ns、WHS +0.016 ns，DRC 0 个错误。设计占用 2725 LUT、1 个 BRAM Tile、2 个 DSP。
- SD 启动镜像已在主机上检查启动分区及 ext4 分区。bitstream、XSA、配套 PS 初始化脚本与报告位于 build/hw。

## 寄存器 ABI

AXI4-Lite 字节地址，相对 0x43c00000，数据宽度 32 位。IRQ 为高电平有效，接 PS 的 IRQ_F2P[0]。启动绘图前先写入渲染地址、坐标和颜色。绘图忙时修改绘图参数会返回 SLVERR。

| 偏移 | 名称 | 含义 |
| --- | --- | --- |
| 0x000 | GPU_STATUS | bit0 GPU 忙，bit1 处于垂直消隐 |
| 0x004 | GPU_CMD | bit[3:0] 操作码 1 清屏、2 矩形、3 直线；bit4 写 1 启动 |
| 0x008 | GPU_COORD0 | bit[9:0] X，bit[25:16] Y |
| 0x00c | GPU_COORD1 | 矩形宽高或直线终点，同样用两个 10 位字段 |
| 0x010 | GPU_COLOR | bit[15:0] RGB565 |
| 0x014 | IRQ_PENDING | 写 1 清除。bit0 绘图完成、bit1 VBlank、bit2 写响应错误、bit3 读响应/协议错误、bit4 扫描欠载 |
| 0x018 | IRQ_ENABLE | bit[4:0] 对应各中断使能 |
| 0x01c | GPU_FB_BASE | 渲染帧物理地址，启动绘图时检查 64 字节对齐及 DDR 范围 |
| 0x020 | ID | RGB565 硬件为 0x474c0003 |
| 0x100 | SCAN_CTRL | bit0 请求启用显示 |
| 0x104 | SCAN_FB_BASE | 下一帧扫描基地址，启用时要求 64 字节对齐和合法 DDR 地址 |
| 0x108 | SCAN_ACTIVE_BASE | 当前硬件正在使用的地址 |
| 0x10c | SCAN_STATUS | bit0 生效的扫描使能，bit1 处于垂直消隐 |
| 0x110 | SCAN_VBLANK_SEQ | 每次进入垂直消隐递增 |
| 0x114 | HDMI_STATUS | bit0 发射器初始化成功，bit1 最近一次初始化遇到总线错误 |

## 资料

- [GlandaGPU Verilog 基线](https://github.com/directorhorse/GlandaGPU_verilog/tree/1b5f75e55e9fbf6a92021e3912b19179ad129e8f)
- [AMD Zynq-7000 PS–PL AXI 接口](https://docs.amd.com/r/en-US/ug585-zynq-7000-SoC-TRM/PS-PL-AXI-Interfaces)
- [Digilent ZedBoard VGA 参考约束](https://github.com/Digilent/digilent-xdc/blob/master/Zedboard-Master.xdc)
