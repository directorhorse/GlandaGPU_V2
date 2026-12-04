# 构建带 RGB565、libdrm 和 fbcon 的 ZedBoard SD 镜像

目标是 Buildroot 2025.02.20 和 Linux 6.6.70-xilinx。先用本仓库 zedboard/build.tcl 生成 RGB565 的 XSA 和 bitstream，再用 zedboard/fsbl.tcl 生成 FSBL。用 zedboard/sd-boot.bif 和可启动 ZedBoard 的 U-Boot ELF 生成 BOOT.BIN。

在已有的 ZedBoard Buildroot 配置上，启用下面的包并接入项目的构建脚本。路径使用 Buildroot 所在发行版可读取的绝对路径。

~~~text
BR2_PACKAGE_LIBDRM=y
BR2_PACKAGE_LIBDRM_INSTALL_TESTS=y
BR2_TARGET_GENERIC_GETTY_PORT="ttyPS0"
BR2_LINUX_KERNEL_CONFIG_FRAGMENT_FILES="<已有的内核片段> <项目路径>/linux/buildroot/fbcon.config"
BR2_ROOTFS_POST_BUILD_SCRIPT="board/zynq/post-build.sh <项目路径>/linux/buildroot/post-build.sh"
BR2_ROOTFS_POST_BUILD_SCRIPT_ARGS="<项目路径>"
~~~

执行 make olddefconfig、make linux-reconfigure，最后执行 make。这里的 make 使用同一个 Buildroot O= 输出目录。post-build hook 使用已经构建的内核树编译驱动，将它和 glanda-smoke 安装到目标根文件系统，并给 tty1 添加登录会话。

在项目目录中组装整卡镜像：

~~~sh
linux/buildroot/pack-rgb565.sh /path/to/buildroot /path/to/output \
    /path/to/BOOT.BIN build/rgb565/glanda-rgb565-sdcard.img
~~~

脚本把 GPU 节点合入 ZedBoard 基础 DTB，并将 BOOT.BIN、内核、extlinux 配置和新根文件系统打包成两分区 SD 镜像。BOOT.BIN 中的 bitstream 必须与驱动匹配，RGB565 版会校验硬件 ID 0x474c0003。

将整卡镜像写入目标 SD 卡，断电插卡。JP9 和 JP10 接 3V3，其余跳线接 GND，连接 HDMI（可选 USB 键盘），然后上电。串口仍可通过 J14 以 115200 8N1 登录。图形终端通过 tty1 提供，VGA 和 HDMI 显示同一画面。

通过串口检查：

~~~sh
cat /proc/fb
ls -l /dev/fb0 /dev/dri/card0 /dev/dri/renderD128
modetest -M glanda-v2 -c -p
echo 'GlandaGPU RGB565 console' > /dev/tty1
~~~

实板验证使用 JTAG 把同版 bitstream、内核和设备树加载到 RAM，并运行同一 Buildroot 根文件系统生成的 initramfs。COM8 确认 fbcon 创建 80×30 终端，modetest 枚举 640×480 的 RG16（RGB565）primary plane，glanda-smoke 通过像素读回和换帧测试。写入 tty1 后帧缓冲内容改变，HDMI 发射器报告初始化完成。整卡镜像的两个分区都已离线读回校验。
