#!/usr/bin/env bash
set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m'

NEED_REBOOT=false

echo -e "${CYAN}=== 1. 检测并安装显卡驱动 (仅针对 NVIDIA GTX 1650) ===${NC}"
GPU_INFO=$(lspci -nn | grep -iE 'vga|3d|display' || true)

if echo "$GPU_INFO" | grep -qiE '10de:1f91|10de:1f99|GTX 1650'; then
    echo -e "${GREEN}命中硬件：NVIDIA GeForce GTX 1650，开始安装与配置驱动...${NC}"

    sudo pacman -S --needed --noconfirm \
        nvidia-open-dkms \
        nvidia-utils \
        nvidia-settings \
        libva-nvidia-driver \
        egl-wayland

    sudo mkdir -p /etc/modprobe.d
    sudo tee /etc/modprobe.d/nvidia.conf > /dev/null <<EOF
options nvidia_drm modeset=1 fbdev=1
options nvidia NVreg_PreserveVideoMemoryAllocations=1
EOF

    if ! grep -q 'nvidia_drm.modeset=1' /etc/default/grub; then
        sudo sed -i 's/^\(GRUB_CMDLINE_LINUX_DEFAULT="[^"]*\)"/\1 nvidia_drm.modeset=1"/' /etc/default/grub
        sudo grub-mkconfig -o /boot/grub/grub.cfg
        echo -e "${GREEN}已写入 nvidia_drm.modeset=1 并重新生成 grub.cfg。${NC}"
    fi

    sudo systemctl enable nvidia-suspend.service nvidia-hibernate.service nvidia-resume.service
    NEED_REBOOT=true
else
    echo -e "${YELLOW}未检测到 GTX 1650，跳过显卡驱动安装。${NC}"
fi

echo -e "${CYAN}=== 2. 检测并安装声卡驱动 (仅针对 AMD 1022:15e2 / 1022:15e3) ===${NC}"
AUDIO_INFO=$(lspci -nn | grep -iE 'audio|multimedia' || true)

if echo "$AUDIO_INFO" | grep -qiE '1022:15e2|1022:15e3'; then
    echo -e "${GREEN}命中硬件：AMD Audio Coprocessor [1022:15e2] / Ryzen HD Audio [1022:15e3]，安装 SOF 固件与 PipeWire...${NC}"
    sudo pacman -S --needed --noconfirm \
        sof-firmware \
        alsa-utils \
        pipewire \
        pipewire-alsa \
        pipewire-pulse \
        pipewire-jack \
        wireplumber

    systemctl --user enable pipewire.service pipewire-pulse.service wireplumber.service 2>/dev/null || true
    NEED_REBOOT=true
else
    echo -e "${YELLOW}未检测到目标 AMD 声卡硬件 ID (1022:15e2/15e3)，跳过声卡配置。${NC}"
fi

echo -e "${CYAN}=== 3. 检测并安装蓝牙驱动 (仅针对 Intel AX200 8086:2723) ===${NC}"
NET_INFO=$(lspci -nn | grep -iE 'network|bluetooth' || true)

if echo "$NET_INFO" | grep -qi '8086:2723'; then
    echo -e "${GREEN}命中硬件：Intel Wi-Fi 6 AX200 [8086:2723] (内置蓝牙)，安装 BlueZ...${NC}"
    sudo pacman -S --needed --noconfirm \
        bluez \
        bluez-utils

    sudo systemctl enable --now bluetooth.service
else
    echo -e "${YELLOW}未检测到 Intel AX200 [8086:2723] 蓝牙模块，跳过蓝牙安装。${NC}"
fi

echo -e "${GREEN}=== 所有硬件驱动检测与安装执行完毕！===${NC}"
if [[ "$NEED_REBOOT" == true ]]; then
    read -rp "$(echo -e "${YELLOW}内核级驱动已更新，是否立即重启使所有驱动生效？[y/N]: ${NC}")" CONFIRM_REBOOT
    if [[ "$CONFIRM_REBOOT" =~ ^[Yy]$ ]]; then
        sudo systemctl reboot
    fi
fi

