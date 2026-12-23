#!/usr/bin/env bash
set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CUSTOM_FONTS_SRC="${SCRIPT_DIR}/fonts"
CUSTOM_FONTS_DST="/usr/share/fonts/ZhaoCustom"

echo -e "${CYAN}=== 1. 配置 pacman NoExtract 规则（永久拦截无用小语种字体） ===${NC}"
# 即使后续其他软件依赖了 noto-fonts，pacman 也会自动跳过解压这些小语种文件
NOEXTRACT_RULE="NoExtract = usr/share/fonts/noto/NotoSans[A-Z]* !usr/share/fonts/noto/NotoSans{CJK,Mono}* usr/share/fonts/noto/NotoSerif[A-Z]* !usr/share/fonts/noto/NotoSerifCJK*"

if ! grep -qF "usr/share/fonts/noto/NotoSans[A-Z]*" /etc/pacman.conf; then
    sudo sed -i "/^\[options\]/a ${NOEXTRACT_RULE}" /etc/pacman.conf
    echo -e "${GREEN}已将 NoExtract 字体过滤规则写入 /etc/pacman.conf。${NC}"
else
    echo -e "${YELLOW}/etc/pacman.conf 已包含字体过滤规则，跳过。${NC}"
fi

echo -e "${CYAN}=== 2. 安装官方源极简核心字体（无 Nerd 图标 / 无 Emoji） ===${NC}"
# noto-fonts-cjk: 思源黑体/宋体 (中日韩 Sans & Serif)
# ttf-fira-code / ttf-jetbrains-mono / ttf-ubuntu-font-family / ttf-dejavu: 纯净原版英文字体
sudo pacman -S --needed --noconfirm \
    noto-fonts-cjk \
    ttf-fira-code \
    ttf-jetbrains-mono \
    ttf-ubuntu-font-family \
    ttf-dejavu

# 精简保留：若 ttf-ubuntu-font-family 安装了非等宽字体而你只要 UbuntuMono，可按需保留或仅留等宽
# 默认全量保留该包（仅包含 Ubuntu Sans / Serif / Mono，不含任何小语种）

echo -e "${CYAN}=== 3. 安装本地精简中文字体（落霞孤鹜文楷 + 全字库宋/楷） ===${NC}"
sudo mkdir -p "$CUSTOM_FONTS_DST"

TARGET_TTFS=(
    "LXGWWenKai-Regular.ttf"
    "LXGWWenKaiMono-Regular.ttf"
    "TW-Sung-98_1.ttf"
    "TW-Kai-98_1.ttf"
)

COPIED_COUNT=0
for ttf in "${TARGET_TTFS[@]}"; do
    if [[ -f "${CUSTOM_FONTS_SRC}/${ttf}" ]]; then
        sudo cp -f "${CUSTOM_FONTS_SRC}/${ttf}" "${CUSTOM_FONTS_DST}/"
        echo -e "${GREEN}已安装自定义字体: ${ttf}${NC}"
        COPIED_COUNT=$((COPIED_COUNT + 1))
    else
        echo -e "${YELLOW}警告：未在 ${CUSTOM_FONTS_SRC}/ 找到 ${ttf}，跳过。${NC}"
    fi
done

if (( COPIED_COUNT > 0 )); then
    sudo chmod 644 "${CUSTOM_FONTS_DST}"/*.ttf
fi

echo -e "${CYAN}=== 4. 清理系统中残留的无用小语种字体 ===${NC}"
# 将你的完整小语种清理列表合并为单次高效 find 扫描删除（修正了重复项与 OttomanSiyaq 拼写）
EXCLUDE_PATTERNS=(
    '*Adlam*' '*Ahom*' '*AnatolianHieroglyphs*' '*Arab*' '*Armenian*' '*Avestan*'
    '*Balinese*' '*Bamum*' '*BassaVah*' '*Batak*' '*Bengali*' '*Bhaiksuki*'
    '*Brahmi*' '*Buginese*' '*Buhid*' '*CanadianAboriginal*' '*Carian*'
    '*CaucasianAlbanian*' '*Chakma*' '*Cham*' '*Cherokee*' '*Coptic*'
    '*Cuneiform*' '*Cypriot*' '*Deseret*' '*Devanagari*' '*Dogra*' '*Duployan*'
    '*EgyptianHieroglyphs*' '*Elbasan*' '*Elymaic*' '*Ethiopic*' '*Georgian*'
    '*Glagolitic*' '*Gothic*' '*Grantha*' '*Gujarati*' '*GunjalaGondi*'
    '*Gurmukh*' '*HanifiRohingya*' '*Hanunoo*' '*Hatran*' '*Hebrew*'
    '*ImperialAramaic*' '*IndicSiyaqNumbers*' '*InscriptionalPahlavi*'
    '*InscriptionalParthian*' '*Javanese*' '*Kaithi*' '*Kannada*' '*KayahLi*'
    '*Kharoshthi*' '*Khmer*' '*Khojki*' '*Khudawadi*' '*Lao*' '*Lepcha*'
    '*Limbu*' '*LinearA*' '*LinearB*' '*Lisu*' '*Lycian*' '*Lydian*'
    '*Mahajani*' '*Malayalam*' '*Mandaic*' '*Manichaean*' '*Marchen*'
    '*MasaramGondi*' '*MayanNumerals*' '*Medefaidrin*' '*MeeteiMayek*'
    '*MendeKikakui*' '*Meroitic*' '*Miao*' '*Modi*' '*Mongolian*' '*Mro*'
    '*Multani*' '*Myanmar*' '*Nabataean*' '*NastaliqUrdu*' '*Newa*'
    '*NewTaiLue*' '*NKo*' '*Nushu*' '*Nyiakeng*' '*Ogham*' '*OlChiki*'
    '*OldHungarian*' '*OldItalic*' '*OldPermic*' '*OldPersian*' '*OldSogdian*'
    '*OldTurkic*' '*Oriya*' '*Osage*' '*Osmanya*' '*PahawhHmong*' '*Palmyrene*'
    '*PauCinHau*' '*PhagsPa*' '*Phoenician*' '*PsalterPahlavi*' '*Rejang*'
    '*Runic*' '*Samaritan*' '*Saurashtra*' '*Sharada*' '*Shavian*' '*Siddham*'
    '*SignWriting*' '*Sinhala*' '*Sogdian*' '*SoraSompeng*' '*Soyombo*'
    '*Sundanese*' '*SylotiNagri*' '*Syriac*' '*Tagalog*' '*Tagbanwa*' '*TaiLe*'
    '*TaiTham*' '*TaiViet*' '*Takri*' '*Tamil*' '*Tangut*' '*Telugu*' '*Thaana*'
    '*Thai*' '*Tibetan*' '*Tifinagh*' '*Tirhuta*' '*Ugaritic*' '*Vai*'
    '*Wancho*' '*WarangCiti*' '*Yezidi*' '*Yi*' '*Zanabazar*' 'Noto*Gothic*'
    '*Garuda*' '*Arundina*' '*Kinnari*' '*Laksaman*' '*Loma*' '*Norasi*'
    '*Purisa*' '*Sawasdee*' '*Tlwg*' '*Umpush*' '*Waree*'
    '*Vithkuqi*' '*Chorasmian*' '*Kawi*' '*NagMundari*' '*NPHmong*' '*tangsa*'
    '*Khitan*' '*Makasar*' '*DivesAkuru*' '*OldUyghur*' '*OttomanSiyaq*'
    '*Toto*' '*CyproMinoan*' '*nandina*'
)

FIND_ARGS=()
for pat in "${EXCLUDE_PATTERNS[@]}"; do
    if [[ ${#FIND_ARGS[@]} -gt 0 ]]; then
        FIND_ARGS+=("-o")
    fi
    FIND_ARGS+=("-iname" "$pat")
done

sudo find /usr/share/fonts -type f \( "${FIND_ARGS[@]}" \) -delete

echo -e "${CYAN}=== 5. 配置 fontconfig 默认字体优先级 (/etc/fonts/local.conf) ===${NC}"
sudo tee /etc/fonts/local.conf > /dev/null <<'EOF'
<?xml version="1.0"?>
<!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
<fontconfig>
  <!-- 默认无衬线字体 (Sans-serif) -->
  <alias>
    <family>sans-serif</family>
    <prefer>
      <family>Noto Sans CJK SC</family>
      <family>Noto Sans CJK TC</family>
      <family>DejaVu Sans</family>
      <family>Ubuntu</family>
    </prefer>
  </alias>

  <!-- 默认衬线字体 (Serif) -->
  <alias>
    <family>serif</family>
    <prefer>
      <family>Noto Serif CJK SC</family>
      <family>TW-Sung</family>
      <family>LXGW WenKai</family>
      <family>DejaVu Serif</family>
    </prefer>
  </alias>

  <!-- 默认等宽字体 (Monospace) -->
  <alias>
    <family>monospace</family>
    <prefer>
      <family>JetBrains Mono</family>
      <family>Fira Code</family>
      <family>Ubuntu Mono</family>
      <family>LXGW WenKai Mono</family>
      <family>DejaVu Sans Mono</family>
    </prefer>
  </alias>
</fontconfig>
EOF

echo -e "${CYAN}=== 6. 刷新系统字体缓存 ===${NC}"
sudo fc-cache -fv

echo -e "${GREEN}=== 精简字体安装与清理全部完成！===${NC}"
echo -e "当前系统已识别字体总数: $(fc-list | wc -l)"

