#!/usr/bin/env bash
set -euo pipefail

# 颜色定义，方便终端阅读
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m'

echo -e "${CYAN}=== 1. 正在扫描物理磁盘与未分配空间 (>100 GiB) ===${NC}"

# 找出当前 Live 系统挂载根或 Ventoy 所在的磁盘，避免误操作 U 盘
LIVE_DEV=""
for mnt in /run/archiso/bootmnt /run/archiso/cowspace /; do
    if mountpoint -q "$mnt" 2>/dev/null; then
        SRC=$(findmnt -n -o SOURCE "$mnt" || true)
        if [[ "$SRC" == /dev/* ]]; then
            PKNAME=$(lsblk -no PKNAME "$SRC" 2>/dev/null | head -n1 || true)
            [[ -n "$PKNAME" ]] && LIVE_DEV="/dev/$PKNAME"
        fi
    fi
done

TARGET_DISK=""
FREE_START_SEC=""
FREE_END_SEC=""
FREE_SIZE_GIB=""

# 遍历所有物理磁盘 (排除 loop, rom, zram 及 Live U盘)
while read -r DEV TYPE RM; do
    [[ "$TYPE" != "disk" ]] && continue
    [[ "$DEV" == "$LIVE_DEV" ]] && continue

    # 获取当前分区表类型
    PTTYPE=$(blkid -o value -s PTTYPE "$DEV" 2>/dev/null || true)
    HAS_PARTS=$(lsblk -ln -o TYPE "$DEV" | grep -c "part" || true)

    # 全新空盘或无任何分区的盘，先检查整盘容量是否 > 100 GiB
    DISK_BYTES=$(blockdev --getsize64 "$DEV")
    DISK_GIB=$(( DISK_BYTES / 1024 / 1024 / 1024 ))

    if [[ -z "$PTTYPE" && "$HAS_PARTS" -eq 0 ]]; then
        if (( DISK_GIB > 100 )); then
            echo -e "${YELLOW}发现全新未初始化磁盘: ${DEV} (总容量: ${DISK_GIB} GiB)${NC}"
            TARGET_DISK="$DEV"
            FREE_SIZE_GIB="$DISK_GIB"
            break
        fi
    else
        # 已有分区表（如装有 Windows 的盘），使用 parted 精确解析最大连续未分配空间（按扇区计算）
        SEC_SIZE=$(blockdev --getss "$DEV")
        # 获取最大连续空闲块的起止扇区及字节数
        BEST_FREE=$(parted -s -m "$DEV" unit s print free 2>/dev/null | awk -F: '
            $5 == "free;" {
                gsub(/s/, "", $2); gsub(/s/, "", $3); gsub(/s/, "", $4);
                if ($4 > max) { max = $4; start = $2; end = $3 }
            }
            END { if (max > 0) print start, end, max }
        ')

        if [[ -n "$BEST_FREE" ]]; then
            read -r S_SEC E_SEC COUNT_SEC <<< "$BEST_FREE"
            FREE_BYTES=$(( COUNT_SEC * SEC_SIZE ))
            FREE_GIB=$(( FREE_BYTES / 1024 / 1024 / 1024 ))

            if (( FREE_GIB > 100 )); then
                echo -e "${GREEN}发现符合条件的磁盘: ${DEV}${NC}"
                echo -e "  分区表类型: ${PTTYPE:-未知} | 最大连续未分配空间: ${FREE_GIB} GiB (扇区 ${S_SEC} -> ${E_SEC})"
                TARGET_DISK="$DEV"
                FREE_START_SEC="$S_SEC"
                FREE_END_SEC="$E_SEC"
                FREE_SIZE_GIB="$FREE_GIB"
                break
            fi
        fi
    fi
done < <(lsblk -dpno NAME,TYPE,RM)

if [[ -z "$TARGET_DISK" ]]; then
    echo -e "${RED}错误：未找到存在超过 100 GiB 未分配空间的磁盘设备！脚本退出。${NC}"
    exit 1
fi

echo ""
lsblk -o NAME,SIZE,FSTYPE,LABEL,PARTTYPE,MOUNTPOINT "$TARGET_DISK"
echo ""

# 询问是否在该设备的未分配空间创建 Arch Linux 分区
read -rp "$(echo -e "${YELLOW}是否确认在 ${TARGET_DISK} 的未分配空间 (${FREE_SIZE_GIB} GiB) 上创建 Arch Linux 分区？[y/N]: ${NC}")" CONFIRM_DISK
if [[ ! "$CONFIRM_DISK" =~ ^[Yy]$ ]]; then
    echo "用户取消操作，退出。"
    exit 0
fi

# 检查如果是全新磁盘，初始化为 GPT 分区表
PTTYPE=$(blkid -o value -s PTTYPE "$TARGET_DISK" 2>/dev/null || true)
HAS_PARTS=$(lsblk -ln -o TYPE "$TARGET_DISK" | grep -c "part" || true)

if [[ -z "$PTTYPE" && "$HAS_PARTS" -eq 0 ]]; then
    echo -e "${CYAN}检测到全新空白磁盘，正在初始化为 GPT 分区表...${NC}"
    sgdisk -o "$TARGET_DISK"
    partprobe "$TARGET_DISK"
    sleep 1
elif [[ "$PTTYPE" == "dos" ]]; then
    echo -e "${RED}错误：${TARGET_DISK} 当前为 MBR (dos) 分区表且已有数据分区，无法直接安全创建 GPT 分区，退出！${NC}"
    exit 1
fi

echo -e "${CYAN}=== 2. 检查现有 EFI 分区 (>= 450 MiB 视为已有 512M 级 EFI) ===${NC}"
# UEFI 标准的 EFI 分区 GPT GUID 为 c12a7328-f81f-11d2-ba4b-00a0c93ec93b
EXISTING_LARGE_EFI=""
while read -r PNAME PTYPE PSIZE_BYTES; do
    if [[ "${PTYPE,,}" == "c12a7328-f81f-11d2-ba4b-00a0c93ec93b" ]]; then
        PSIZE_MIB=$(( PSIZE_BYTES / 1024 / 1024 ))
        echo -e "检测到现有 EFI 分区: ${PNAME} (大小: ${PSIZE_MIB} MiB)"
        # 兼容 500MiB ~ 512MB (约 488MiB) 的 512M 级 EFI 分区；不超过 300M 的 Windows EFI 会被跳过
        if (( PSIZE_MIB >= 450 )); then
            EXISTING_LARGE_EFI="$PNAME"
            break
        fi
    fi
done < <(lsblk -bpno NAME,PARTTYPE,SIZE "$TARGET_DISK" | tail -n +2)

NEED_NEW_EFI=false
EFI_PART=""

if [[ -n "$EXISTING_LARGE_EFI" ]]; then
    echo -e "${GREEN}已存在 512M 级 EFI 分区 (${EXISTING_LARGE_EFI})，将直接复用，不再新建 EFI 分区。${NC}"
    EFI_PART="$EXISTING_LARGE_EFI"
else
    echo -e "${YELLOW}未在 ${TARGET_DISK} 上找到 512M 级的 EFI 分区（若仅有 <=300M 的 Windows EFI 将被忽略）。${NC}"
    read -rp "$(echo -e "${YELLOW}是否在该未分配空间中新建一个 512M 的 EFI 分区 (卷标 linux_efi, FAT32) 用于放置 GRUB 和引导？[y/N]: ${NC}")" CONFIRM_EFI
    if [[ ! "$CONFIRM_EFI" =~ ^[Yy]$ ]]; then
        echo "用户选择不新建 EFI 分区，脚本退出。"
        exit 0
    fi
    NEED_NEW_EFI=true
fi

echo -e "${CYAN}=== 3. 开始创建分区 ===${NC}"

# 辅助函数：根据磁盘名和分区号拼接正确路径 (处理 nvme0n1pX 与 sdaX 差异)
get_part_path() {
    local disk="$1"
    local num="$2"
    if [[ "$disk" =~ [0-9]$ ]]; then
        echo "${disk}p${num}"
    else
        echo "${disk}${num}"
    fi
}

# 获取当前最大分区号，确保绝对不覆盖已有 Windows 分区号
MAX_PART_NUM=$(sgdisk -p "$TARGET_DISK" | awk '/^[[:space:]]+[0-9]+/ {print $1}' | sort -n | tail -n1)
MAX_PART_NUM=${MAX_PART_NUM:-0}

# 计算起始扇区 (若是全新盘则从 sgdisk 默认 2048 扇区开始；若已有分区则对齐到未分配空间起点)
START_ARG="0"
if [[ -n "$FREE_START_SEC" ]]; then
    # 向上对齐到 2048 扇区边界 (1MiB 对齐)，避免跨扇区警告
    ALIGNED_START=$(( ((FREE_START_SEC + 2047) / 2048) * 2048 ))
    START_ARG="${ALIGNED_START}"
fi

ROOT_PART=""

if [[ "$NEED_NEW_EFI" == true ]]; then
    EFI_NUM=$(( MAX_PART_NUM + 1 ))
    ROOT_NUM=$(( MAX_PART_NUM + 2 ))

    echo -e "正在创建分区 #${EFI_NUM}: 512MiB EFI 分区 (类型 EF00, 卷标 linux_efi)..."
    sgdisk -n "${EFI_NUM}:${START_ARG}:+512M" -t "${EFI_NUM}:EF00" -c "${EFI_NUM}:linux_efi" "$TARGET_DISK"

    echo -e "正在创建分区 #${ROOT_NUM}: 剩余全部空间作为 Linux Root (类型 8304, 卷标 linux_root)..."
    sgdisk -n "${ROOT_NUM}:0:0" -t "${ROOT_NUM}:8304" -c "${ROOT_NUM}:linux_root" "$TARGET_DISK"

    EFI_PART=$(get_part_path "$TARGET_DISK" "$EFI_NUM")
    ROOT_PART=$(get_part_path "$TARGET_DISK" "$ROOT_NUM")
else
    ROOT_NUM=$(( MAX_PART_NUM + 1 ))

    echo -e "正在创建分区 #${ROOT_NUM}: 剩余全部空间作为 Linux Root (类型 8304, 卷标 linux_root)..."
    sgdisk -n "${ROOT_NUM}:${START_ARG}:0" -t "${ROOT_NUM}:8304" -c "${ROOT_NUM}:linux_root" "$TARGET_DISK"

    ROOT_PART=$(get_part_path "$TARGET_DISK" "$ROOT_NUM")
fi

# 通知内核重新读取分区表并等待设备节点就绪
partprobe "$TARGET_DISK"
udevadm settle
sleep 1

echo -e "${CYAN}=== 4. 格式化新建分区 ===${NC}"

if [[ "$NEED_NEW_EFI" == true ]]; then
    echo -e "正在格式化 ${EFI_PART} 为 FAT32 (卷标: linux_efi)..."
    mkfs.fat -F 32 -n "linux_efi" "$EFI_PART"
fi

echo -e "正在格式化 ${ROOT_PART} 为 ext4 (卷标: linux_root)..."
mkfs.ext4 -F -L "linux_root" "$ROOT_PART"

echo -e "${CYAN}=== 5. 挂载分区到 /mnt 与 /mnt/boot ===${NC}"
mount -t ext4 "$ROOT_PART" /mnt
mkdir -p /mnt/boot
mount "$EFI_PART" /mnt/boot

echo -e "${GREEN}=== 分区、格式化与挂载全部完成！===${NC}"
lsblk -o NAME,SIZE,FSTYPE,LABEL,PARTLABEL,PARTTYPE,MOUNTPOINT "$TARGET_DISK"

