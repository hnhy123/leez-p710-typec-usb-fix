#!/bin/bash
# Leez P710 (RK3399) Armbian Type-C U盘修复 —— 设备端一键安装
#
# 重新烧写固件后,联网执行即可打上补丁:
#   wget -qO install.sh https://raw.githubusercontent.com/hnhy123/leez-p710-typec-usb-fix/main/install.sh
#   bash install.sh
#
# 其他用法:
#   bash install.sh ./rk3399-leez-p710-fixed.dtb   # 使用本地 dtb(无法直连 GitHub 时)
#   DRYRUN=1 bash install.sh                       # 只检查不写入
#
# 原理与内容见仓库 README.md。执行后需 reboot 生效。

set -e
BASE="https://raw.githubusercontent.com/hnhy123/leez-p710-typec-usb-fix/main"
MD5_FIX="f84c3c5c193da184e418c7ffc0a47105"
KVER_BASE="6.18.56-current-rockchip64"

echo "== Leez P710 Type-C USB fix =="

# --- 1. 定位 dtb ---
DTB=$(ls -d /boot/dtb-*/rockchip/rk3399-leez-p710.dtb 2>/dev/null | head -1)
if [ -z "$DTB" ]; then
    echo "错误: 未找到 /boot/dtb-*/rockchip/rk3399-leez-p710.dtb"
    echo "请确认运行环境是 Armbian (rockchip64 family) 且已烧写官方固件。"
    exit 1
fi
echo "目标 dtb : $DTB"
echo "当前内核 : $(uname -r)"

if [ "$(uname -r)" != "$KVER_BASE" ]; then
    echo "注意: 内核版本与本补丁基线($KVER_BASE)不同。"
    echo "      dtb 为数据格式,一般仍可工作;若 USB 仍异常,请按 README 手动重新打补丁。"
fi

# --- 2. 取修复 dtb ---
SRC="/tmp/rk3399-leez-p710-fixed.dtb.$$"
if [ $# -ge 1 ] && [ -f "$1" ]; then
    echo "来源     : 本地文件 $1"
    cp "$1" "$SRC"
else
    echo "来源     : $BASE/rk3399-leez-p710-fixed.dtb"
    if ! wget -q -T 30 -t 3 -O "$SRC" "$BASE/rk3399-leez-p710-fixed.dtb"; then
        echo "错误: 从 GitHub 下载失败(网络受限?)。"
        echo "替代方案: 在 PC 上下载仓库里的 rk3399-leez-p710-fixed.dtb,"
        echo "          scp 到设备后执行: bash install.sh /path/to/rk3399-leez-p710-fixed.dtb"
        rm -f "$SRC"
        exit 1
    fi
fi

# --- 3. 校验 ---
M=$(md5sum "$SRC" | awk '{print $1}')
if [ "$M" != "$MD5_FIX" ]; then
    echo "错误: dtb 校验失败 (md5=$M, 期望 $MD5_FIX),已放弃安装。"
    rm -f "$SRC"
    exit 1
fi
echo "dtb 校验 : OK ($M)"

# --- 4. 状态检查 ---
CUR=$(md5sum "$DTB" | awk '{print $1}')
if [ "$CUR" = "$MD5_FIX" ]; then
    echo "当前 dtb 已是修复版,无需重复安装。"
    rm -f "$SRC"
    exit 0
fi

if [ "$DRYRUN" = "1" ]; then
    echo "[dry-run] 将执行:"
    echo "  cp -a $DTB $DTB.orig   (备份原版)"
    echo "  cp $SRC $DTB           (替换)"
    echo "  reboot                 (重启生效)"
    rm -f "$SRC"
    exit 0
fi

# --- 5. 备份 + 安装 ---
[ -f "$DTB.orig" ] || cp -a "$DTB" "$DTB.orig"
echo "备份原版 : $DTB.orig"
cp "$SRC" "$DTB"
rm -f "$SRC"
sync
echo "安装完成!"

# --- 6. 重启提示 ---
if [ -t 0 ]; then
    printf "是否立即重启? [y/N] "
    read -r ans
    case "$ans" in
        y|Y) reboot ;;
        *) echo "稍后手动执行: reboot" ;;
    esac
else
    echo "请手动执行: reboot"
fi

echo ""
echo "重启后验证(插入U盘):"
echo "  cat /sys/class/typec/port0/data_role   # 应显示 [host] device"
echo "  lsusb / lsblk                          # 应看到U盘"
