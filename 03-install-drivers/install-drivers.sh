#!/usr/bin/env bash
set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m'

echo -e "${CYAN}=== 1. 检测显卡硬件型号 ===${NC}"
GPU_INFO=$(lspci | grep -iE 'vga|3d|display' || true)
echo -e "当前检测到显卡设备:\n${GPU_INFO}"

if echo "$GPU_INFO" | grep -qi "GTX 1650"; then
    echo -e "${GREEN}命中条件：检测到 NVIDIA GeForce GTX 1650，开始安装与配置驱动...${NC}"

    echo -e "${CYAN}--- [1/4] 安装 NVIDIA 开源内核模块与工具包 ---${NC}"
    sudo pacman -S --needed --noconfirm \
        nvidia-open-dkms \
        nvidia-utils \
        nvidia-settings \
        libva-nvidia-driver \
        egl-wayland

    echo -e "${CYAN}--- [2/4] 配置内核模块参数 (modeset & fbdev 加速启动与帧缓冲) ---${NC}"
    sudo mkdir -p /etc/modprobe.d
    sudo tee /etc/modprobe.d/nvidia.conf > /dev/null <<EOF
options nvidia_drm modeset=1 fbdev=1
options nvidia NVreg_PreserveVideoMemoryAllocations=1
EOF

    echo -e "${CYAN}--- [3/4] 更新 GRUB 启动参数 (nvidia_drm.modeset=1) ---${NC}"
    if ! grep -q 'nvidia_drm.modeset=1' /etc/default/grub; then
        sudo sed -i 's/^\(GRUB_CMDLINE_LINUX_DEFAULT="[^"]*\)"/\1 nvidia_drm.modeset=1"/' /etc/default/grub
        sudo grub-mkconfig -o /boot/grub/grub.cfg
        echo -e "${GREEN}已写入 nvidia_drm.modeset=1 并重新生成 grub.cfg。${NC}"
    else
        echo -e "${YELLOW}GRUB 启动参数中已包含 nvidia_drm.modeset=1，跳过重复写入。${NC}"
    fi

    echo -e "${CYAN}--- [4/4] 启用笔记本休眠唤醒电源服务 ---${NC}"
    sudo systemctl enable nvidia-suspend.service nvidia-hibernate.service nvidia-resume.service

    echo -e "${GREEN}=== GTX 1650 显卡驱动与启动优化配置完成！===${NC}"
    read -rp "$(echo -e "${YELLOW}需要重启以加载 NVIDIA 驱动并测试启动速度，是否立即重启？[y/N]: ${NC}")" CONFIRM_REBOOT
    if [[ "$CONFIRM_REBOOT" =~ ^[Yy]$ ]]; then
        sudo systemctl reboot
    fi
else
    echo -e "${YELLOW}未检测到 GTX 1650 显卡，跳过 GTX 1650 专属驱动安装。${NC}"
fi

