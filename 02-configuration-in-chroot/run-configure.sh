#!/usr/bin/env bash
set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if ! mountpoint -q /mnt || ! mountpoint -q /mnt/boot; then
    echo -e "${RED}错误：检测到 /mnt 或 /mnt/boot 未挂载！无法执行配置。${NC}"
    exit 1
fi

echo -e "${CYAN}=== 1. 从 Live 环境提取当前 Wi-Fi 配置 (iwd) ===${NC}"
# Arch ISO 默认使用 iwd 管理 Wi-Fi，配置保存在 /var/lib/iwd/<SSID>.psk
mkdir -p /mnt/tmp/live-wifi
if compgen -G "/var/lib/iwd/*.psk" > /dev/null; then
    cp /var/lib/iwd/*.psk /mnt/tmp/live-wifi/
    echo -e "${GREEN}已检测到 Live 环境的 Wi-Fi 配置文件，将自动转换为 wpa_supplicant 配置。${NC}"
else
    echo -e "${YELLOW}未在 /var/lib/iwd/ 找到已连接的 Wi-Fi 记录（可能是有线连接），稍后将提示手动输入。${NC}"
fi

# 确保最新的 configure-basic.sh 已同步到 /mnt 内部
mkdir -p /mnt/root/archlinux-installation/02-configuration-in-chroot
cp "$SCRIPT_DIR/configure-basic.sh" /mnt/root/archlinux-installation/02-configuration-in-chroot/
chmod +x /mnt/root/archlinux-installation/02-configuration-in-chroot/configure-basic.sh

echo -e "${CYAN}=== 2. 进入 arch-chroot /mnt 执行系统基础配置 ===${NC}"
arch-chroot /mnt /root/archlinux-installation/02-configuration-in-chroot/configure-basic.sh

# 清理临时提取的 Wi-Fi 文件
rm -rf /mnt/tmp/live-wifi

echo ""
echo -e "${GREEN}=== chroot 内所有基础配置已全部完成！===${NC}"
read -rp "$(echo -e "${YELLOW}是否立即卸载 /mnt 分区并重启笔记本 (systemctl reboot)？[y/N]: ${NC}")" CONFIRM_REBOOT
if [[ "$CONFIRM_REBOOT" =~ ^[Yy]$ ]]; then
    echo -e "${CYAN}正在安全卸载 /mnt 所有挂载点...${NC}"
    cd /
    umount -R /mnt
    echo -e "${GREEN}卸载完成！正在重启（请留意拔掉 Ventoy U 盘，或从启动菜单选择新系统）...${NC}"
    sleep 2
    systemctl reboot
else
    echo -e "${YELLOW}已跳过卸载与重启。你可以手动检查 /mnt 后执行 umount -R /mnt && systemctl reboot。${NC}"
fi

