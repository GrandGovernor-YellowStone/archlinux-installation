#!/usr/bin/env bash
set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m'

echo -e "${CYAN}=== 1. 安装精简版 KDE Plasma 核心组件 (纯 Wayland) ===${NC}"
# 不安装 plasma 全家桶，也不安装任何 x11 会话或 xf86-video 驱动
sudo pacman -S --needed --noconfirm \
    plasma-desktop \
    kdecoration \
    kscreen \
    plasma-pa \
    bluedevil \
    powerdevil \
    sddm \
    sddm-kcm \
    kde-gtk-config \
    xdg-desktop-portal-kde

echo -e "${CYAN}=== 2. 安装基础桌面工具与终端 (Konsole / Dolphin / Kate / Kitty / Fish) ===${NC}"
sudo pacman -S --needed --noconfirm \
    konsole \
    dolphin \
    kate \
    kitty \
    fish \
    ark

echo -e "${CYAN}=== 3. 安装截图工具 Spectacle 与 OCR 文字识别数据包 ===${NC}"
sudo pacman -S --needed --noconfirm \
    spectacle \
    tesseract \
    tesseract-data-chi_sim \
    tesseract-data-eng

echo -e "${CYAN}=== 4. 配置 SDDM 为 Wayland 后端并启用开机自启 ===${NC}"
# 让 SDDM 登录界面本身也默认运行在 Wayland (kwin_wayland) 下，避免拉起额外 Xorg 进程
sudo mkdir -p /etc/sddm.conf.d
sudo tee /etc/sddm.conf.d/10-wayland.conf > /dev/null <<EOF
[General]
DisplayServer=wayland
GreeterEnvironment=QT_WAYLAND_SHELL_INTEGRATION=layer-shell

[Wayland]
CompositorCommand=kwin_wayland --drm --no-lockscreen --no-global-shortcuts --locale1
EOF

sudo systemctl enable sddm.service

echo -e "${GREEN}=== 精简版 KDE Plasma (纯 Wayland) 安装完成！===${NC}"
echo -e "${YELLOW}提示：建议先运行下一个输入法安装脚本 (install-ime.sh) 后再启动 SDDM 或重启，也可现在立即启动。${NC}"
read -rp "$(echo -e "${YELLOW}是否现在立即启动 SDDM 进入桌面 (systemctl start sddm)？[y/N]: ${NC}")" START_NOW
if [[ "$START_NOW" =~ ^[Yy]$ ]]; then
    sudo systemctl start sddm.service
fi

