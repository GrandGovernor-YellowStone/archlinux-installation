#!/usr/bin/env bash
set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m'

echo -e "${CYAN}--- [Chroot 1/6] 设置时区与硬件时钟 ---${NC}"
ln -sf /usr/share/zoneinfo/Asia/Shanghai /etc/localtime
hwclock --systohc

echo -e "${CYAN}--- [Chroot 2/6] 配置语言区域 (Locale) ---${NC}"
sed -i 's/^#en_US.UTF-8 UTF-8/en_US.UTF-8 UTF-8/' /etc/locale.gen
sed -i 's/^#zh_CN.UTF-8 UTF-8/zh_CN.UTF-8 UTF-8/' /etc/locale.gen
locale-gen
echo "LANG=en_US.UTF-8" > /etc/locale.conf

echo -e "${CYAN}--- [Chroot 3/6] 设置主机名 (Hostname) ---${NC}"
HOST_NAME=""
while [[ -z "$HOST_NAME" ]]; do
    read -rp "$(echo -e "${YELLOW}请输入本机的主机名 (Hostname，例如 arch-laptop): ${NC}")" HOST_NAME
done
echo "$HOST_NAME" > /etc/hostname
cat > /etc/hosts <<EOF
127.0.0.1   localhost
::1         localhost
127.0.1.1   ${HOST_NAME}.localdomain ${HOST_NAME}
EOF
echo -e "${GREEN}主机名已设置为: ${HOST_NAME}${NC}"

echo -e "${CYAN}--- [Chroot 4/6] 安装与配置 GRUB 引导 (含 Windows 双系统探测) ---${NC}"
grub-install --target=x86_64-efi --efi-directory=/boot --bootloader-id=GRUB

# 开启 os-prober 以自动识别 Windows 引导项
if grep -q '^#GRUB_DISABLE_OS_PROBER=false' /etc/default/grub; then
    sed -i 's/^#GRUB_DISABLE_OS_PROBER=false/GRUB_DISABLE_OS_PROBER=false/' /etc/default/grub
elif ! grep -q '^GRUB_DISABLE_OS_PROBER=false' /etc/default/grub; then
    echo 'GRUB_DISABLE_OS_PROBER=false' >> /etc/default/grub
fi

grub-mkconfig -o /boot/grub/grub.cfg

echo -e "${CYAN}--- [Chroot 5/6] 自动识别无线网卡并配置 wpa_supplicant + dhcpcd + sshd ---${NC}"
# 自动查找无线网卡名称 (例如 wlan0 或 wlp2s0)
WIFI_IFACE=""
for net_dev in /sys/class/net/*; do
    if [[ -d "${net_dev}/wireless" ]]; then
        WIFI_IFACE=$(basename "$net_dev")
        break
    fi
done

mkdir -p /etc/wpa_supplicant

if [[ -n "$WIFI_IFACE" ]]; then
    echo -e "${GREEN}自动检测到无线网卡: ${WIFI_IFACE}${NC}"
    WPA_CONF="/etc/wpa_supplicant/wpa_supplicant-${WIFI_IFACE}.conf"

    cat > "$WPA_CONF" <<EOF
ctrl_interface=/run/wpa_supplicant
update_config=1
country=CN
EOF

    # 尝试从 Live 环境拷贝过来的 iwd .psk 文件自动提取 SSID 和密码
    ADDED_WIFI=false
    if compgen -G "/tmp/live-wifi/*.psk" > /dev/null; then
        for psk_file in /tmp/live-wifi/*.psk; do
            # 文件名即 SSID (若含 = 十六进制编码则做解码)
            RAW_NAME=$(basename "$psk_file" .psk)
            if [[ "$RAW_NAME" == =* ]]; then
                HEX_STR="${RAW_NAME#=}"
                SSID=$(echo "$HEX_STR" | xxd -r -p 2>/dev/null || echo "$RAW_NAME")
            else
                SSID="$RAW_NAME"
            fi

            PASSPHRASE=$(awk -F= '/^Passphrase=/ {print $2}' "$psk_file" | head -n1)
            PSK_HASH=$(awk -F= '/^PreSharedKey=/ {print $2}' "$psk_file" | head -n1)

            if [[ -n "$PASSPHRASE" ]]; then
                echo -e "${GREEN}自动迁移 Live 环境 Wi-Fi: ${SSID}${NC}"
                wpa_passphrase "$SSID" "$PASSPHRASE" >> "$WPA_CONF"
                ADDED_WIFI=true
            elif [[ -n "$PSK_HASH" ]]; then
                echo -e "${GREEN}自动迁移 Live 环境 Wi-Fi (PSK): ${SSID}${NC}"
                cat >> "$WPA_CONF" <<EOF
network={
    ssid="${SSID}"
    psk=${PSK_HASH}
}
EOF
                ADDED_WIFI=true
            fi
        done
    fi

    # 如果 Live 环境没有记录，则交互式询问一次
    if [[ "$ADDED_WIFI" == false ]]; then
        read -rp "$(echo -e "${YELLOW}未检测到预设 Wi-Fi，请输入 Wi-Fi 名称 (SSID，直接回车跳过): ${NC}")" INPUT_SSID
        if [[ -n "$INPUT_SSID" ]]; then
            read -rsp "$(echo -e "${YELLOW}请输入 Wi-Fi 密码: ${NC}")" INPUT_PSK
            echo ""
            wpa_passphrase "$INPUT_SSID" "$INPUT_PSK" >> "$WPA_CONF"
        fi
    fi

    chmod 600 "$WPA_CONF"
    systemctl enable "wpa_supplicant@${WIFI_IFACE}.service"
else
    echo -e "${YELLOW}未检测到无线网卡，跳过 wpa_supplicant 配置。${NC}"
fi

# 启用 dhcpcd、systemd-resolved (确保 DNS 解析正常) 以及 sshd 开机自启
systemctl enable dhcpcd.service
systemctl enable systemd-resolved.service
systemctl enable sshd.service

echo -e "${CYAN}--- [Chroot 6/6] 配置 root 密码与普通用户 zhao (免密 sudo) ---${NC}"
echo -e "${YELLOW}请设置 root 超级管理员密码：${NC}"
passwd

if ! id "zhao" &>/dev/null; then
    useradd -m -g users -G wheel zhao
fi
echo -e "${YELLOW}请设置日常用户 zhao 的登录密码：${NC}"
passwd zhao

# 使用 sudoers.d 独立文件配置免密 sudo，并校验语法安全
echo "zhao ALL=(ALL:ALL) NOPASSWD:ALL" > /etc/sudoers.d/zhao
chmod 0440 /etc/sudoers.d/zhao
visudo -cf /etc/sudoers.d/zhao

echo -e "${GREEN}--- Chroot 内部配置执行完毕！---${NC}"

