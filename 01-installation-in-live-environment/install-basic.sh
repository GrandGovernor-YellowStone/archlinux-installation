#!/usr/bin/env bash
set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m'

# 前置检查：确保 /mnt 和 /mnt/boot 已经挂载
if ! mountpoint -q /mnt || ! mountpoint -q /mnt/boot; then
    echo -e "${RED}错误：检测到 /mnt 或 /mnt/boot 尚未挂载！请先运行 fdisk.sh。${NC}"
    exit 1
fi

echo -e "${CYAN}=== 1. 使用 reflector 测试中国大陆镜像站速度并筛选前 3 个 ===${NC}"

# 先停止 Live 系统后台可能正在自动运行的 reflector.service，防止文件锁冲突
systemctl stop reflector.service 2>/dev/null || true

TMP_MIRROR=$(mktemp)
trap 'rm -f "$TMP_MIRROR"' EXIT

# 优先测试 HTTPS 协议，若失败则自动回退到 HTTP 协议
if ! reflector --country China --protocol https --latest 8 --number 3 --sort rate --save "$TMP_MIRROR"; then
    echo -e "${YELLOW}HTTPS 镜像获取失败，尝试使用 HTTP 协议测速...${NC}"
    reflector --country China --protocol http --latest 8 --number 3 --sort rate --save "$TMP_MIRROR"
fi

# 提取测速最快的最多 3 条 Server 行
mapfile -t SERVERS < <(grep -E '^Server\s*=' "$TMP_MIRROR" | head -n 3)

if [[ ${#SERVERS[@]} -eq 0 ]]; then
    echo -e "${RED}错误：reflector 未能获取到可用的中国镜像站！请检查网络连接。${NC}"
    exit 1
fi

echo -e "${CYAN}=== 2. 写入 /etc/pacman.d/mirrorlist (仅启用最快第 1 个，其余 2 个加 # 注释) ===${NC}"
: > /etc/pacman.d/mirrorlist

for i in "${!SERVERS[@]}"; do
    LINE="${SERVERS[$i]}"
    if [[ "$i" -eq 0 ]]; then
        echo "## 最快镜像 (已启用)" >> /etc/pacman.d/mirrorlist
        echo "$LINE" >> /etc/pacman.d/mirrorlist
        echo -e "${GREEN}已启用最快镜像: ${LINE}${NC}"
    else
        echo "## 备用镜像 #$((i + 1))" >> /etc/pacman.d/mirrorlist
        echo "#${LINE}" >> /etc/pacman.d/mirrorlist
        echo -e "已写入备用镜像 (已注释): #${LINE}"
    fi
done

echo -e "${CYAN}=== 3. 强制刷新软件包数据库 (pacman -Syy) ===${NC}"
pacman -Syy

echo -e "${CYAN}=== 4. 检测 CPU 架构以确定微码包 ===${NC}"
CPU_VENDOR=$(lscpu | awk -F: '/Vendor ID:/ {gsub(/^[ \t]+|[ \t]+$/, "", $2); print $2}' || true)
UCODE_PKG=""

case "$CPU_VENDOR" in
    GenuineIntel)
        UCODE_PKG="intel-ucode"
        echo -e "${GREEN}检测到 Intel 处理器，将自动安装: intel-ucode${NC}"
        ;;
    AuthenticAMD)
        UCODE_PKG="amd-ucode"
        echo -e "${GREEN}检测到 AMD 处理器，将自动安装: amd-ucode${NC}"
        ;;
    *)
        echo -e "${YELLOW}未能自动识别 CPU 品牌 (Vendor ID: '${CPU_VENDOR:-未知}')。${NC}"
        echo "请选择要安装的微码包："
        echo "  1) intel-ucode (Intel 处理器)"
        echo "  2) amd-ucode   (AMD 处理器)"
        echo "  3) 不安装微码"
        read -rp "请输入选项 [1/2/3]: " UCODE_CHOICE
        case "$UCODE_CHOICE" in
            1) UCODE_PKG="intel-ucode" ;;
            2) UCODE_PKG="amd-ucode" ;;
            *) UCODE_PKG="" ;;
        esac
        ;;
esac

echo -e "${CYAN}=== 5. 使用 pacstrap 安装基础系统与全部工具 ===${NC}"
PACKAGES=(
    base
    base-devel
    linux
    linux-headers
    linux-firmware
    neovim
    wpa_supplicant
    dhcpcd
    git
    openssh
    grub
    efibootmgr
    os-prober
    dosfstools
    mtools
    curl
    hdparm
    lshw
    inxi
    smartmontools
    net-tools
    man-db
)

if [[ -n "$UCODE_PKG" ]]; then
    PACKAGES+=("$UCODE_PKG")
fi

echo -e "即将安装以下软件包: ${GREEN}${PACKAGES[*]}${NC}"
pacstrap -K /mnt "${PACKAGES[@]}"

# 同步当前仓库到新系统 /mnt/root/ 下，方便下一步 arch-chroot 后直接运行 configure-basic.sh
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [[ -d "$REPO_ROOT/.git" ]]; then
    echo -e "${CYAN}正在将仓库目录同步至 /mnt/root/$(basename "$REPO_ROOT") 以便 chroot 后使用...${NC}"
    rm -rf "/mnt/root/$(basename "$REPO_ROOT")"
    cp -r "$REPO_ROOT" /mnt/root/
fi

echo -e "${GREEN}=== 基础系统与工具安装全部完成！===${NC}"
echo -e "提示：尚未生成 fstab。下一步请先生成 fstab 或执行 ${YELLOW}arch-chroot /mnt${NC} 后运行 ${YELLOW}configure-basic.sh${NC}。"

