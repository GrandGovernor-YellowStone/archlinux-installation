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

echo -e "${CYAN}=== 1. 测试国内三大 Arch 镜像站连接与下载速度 ===${NC}"

declare -A MIRROR_NAMES=(
    ["tuna"]="清华大学 (TUNA)"
    ["ustc"]="中国科学技术大学 (USTC)"
    ["sjtu"]="上海交通大学 (SJTUG)"
)

declare -A MIRROR_URLS=(
    ["tuna"]="https://tsinghua.edu.cn"
    ["ustc"]="https://ustc.edu.cn"
    ["sjtu"]="https://sjtu.edu.cn"
)

# 用于测速的具体文件地址 (core.db 约 130KB~150KB，能准确反映真实下载带宽)
declare -A TEST_URLS=(
    ["tuna"]="https://tsinghua.edu.cn"
    ["ustc"]="https://ustc.edu.cn"
    ["sjtu"]="https://sjtu.edu.cn"
)

RESULTS_FILE=$(mktemp)
trap 'rm -f "$RESULTS_FILE"' EXIT

for key in tuna ustc sjtu; do
    name="${MIRROR_NAMES[$key]}"
    t_url="${TEST_URLS[$key]}"
    echo -ne "正在测试 ${name} ... "

    # 超时设 8 秒，返回 HTTP状态码 和 平均下载字节速度
    OUT=$(curl -sL -o /dev/null --connect-timeout 5 --max-time 8 -w "%{http_code} %{speed_download}" "$t_url" || echo "000 0")
    HTTP_CODE=$(echo "$OUT" | awk '{print $1}')
    SPEED_BPS=$(echo "$OUT" | awk '{print $2}')

    if [[ "$HTTP_CODE" == "200" ]]; then
        SPEED_KBS=$(awk -v bps="$SPEED_BPS" 'BEGIN { printf "%.1f", bps / 1024 }')
        echo -e "${GREEN}连通成功 (${SPEED_KBS} KB/s)${NC}"
        echo "${SPEED_BPS} ${key}" >> "$RESULTS_FILE"
    else
        echo -e "${RED}连接失败 (HTTP ${HTTP_CODE})${NC}"
    fi
done

if [[ ! -s "$RESULTS_FILE" ]]; then
    echo -e "${RED}错误：清华、中科大、上交三个镜像站均无法连接！请检查网络后重试。${NC}"
    exit 1
fi

echo -e "${CYAN}=== 2. 写入 /etc/pacman.d/mirrorlist ===${NC}"
# 清空现有 mirrorlist
: > /etc/pacman.d/mirrorlist

# 按速度从高到低排序，最快的一条不加 #，其余可连通的加 #
INDEX=0
while read -r SPEED_BPS KEY; do
    URL="${MIRROR_URLS[$KEY]}"
    NAME="${MIRROR_NAMES[$KEY]}"
    SPEED_KBS=$(awk -v bps="$SPEED_BPS" 'BEGIN { printf "%.1f", bps / 1024 }')

    if [[ "$INDEX" -eq 0 ]]; then
        echo "## ${NAME} (${SPEED_KBS} KB/s - 最快已启用)" >> /etc/pacman.d/mirrorlist
        echo "Server = ${URL}" >> /etc/pacman.d/mirrorlist
        echo -e "${GREEN}已选定最快镜像: ${NAME} (${SPEED_KBS} KB/s)${NC}"
    else
        echo "## ${NAME} (${SPEED_KBS} KB/s)" >> /etc/pacman.d/mirrorlist
        echo "#Server = ${URL}" >> /etc/pacman.d/mirrorlist
    fi
    INDEX=$((INDEX + 1))
done < <(sort -rn -k1,1 "$RESULTS_FILE")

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

# 顺手将当前仓库复制到新系统 /mnt/root/ 下，方便下一步 arch-chroot 后直接运行 configure-basic.sh
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [[ -d "$REPO_ROOT/.git" ]]; then
    echo -e "${CYAN}正在将仓库目录同步至 /mnt/root/$(basename "$REPO_ROOT") 以便 chroot 后使用...${NC}"
    rm -rf "/mnt/root/$(basename "$REPO_ROOT")"
    cp -r "$REPO_ROOT" /mnt/root/
fi

echo -e "${GREEN}=== 基础系统与工具安装全部完成！===${NC}"
echo -e "提示：尚未生成 fstab。下一步请先生成 fstab 或执行 ${YELLOW}arch-chroot /mnt${NC} 后运行 ${YELLOW}configure-basic.sh${NC}。"

