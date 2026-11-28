#!/bin/bash
# LeeZ P710 Type-C 修复:重刷 dtb(内核升级后重新执行)
# 用法: ./reapply_dtb_fix.sh <设备IP>   (默认 10.161.175.55)
# 需要: sshpass 或已配置 ssh 免密;修复 dtb 在本目录
set -e
DEV_IP=${1:-10.161.175.55}
DTB=rk3399-leez-p710-fixed.dtb
HERE="$(cd "$(dirname "$0")" && pwd)"

[ -f "$HERE/$DTB" ] || { echo "缺少 $DTB"; exit 1; }
echo ">> 检查设备连通性..."
ping -c 2 -W 2 "$DEV_IP" >/dev/null

echo ">> 上传 dtb..."
scp "$HERE/$DTB" "root@$DEV_IP:/root/p710-fixed.dtb"

echo ">> 设备端安装(自动备份原文件为 .orig)..."
ssh "root@$DEV_IP" '
D=$(ls -d /boot/dtb-*/rockchip/rk3399-leez-p710.dtb | head -1)
echo "目标: $D"
[ -f "$D.orig" ] || cp -a "$D" "$D.orig"
cp /root/p710-fixed.dtb "$D"
md5sum "$D" /root/p710-fixed.dtb
rm -f /root/p710-fixed.dtb
sync
echo ">> 重启..."
reboot
'
echo ">> 完成。重启后验证: cat /sys/class/typec/port0/data_role  应为 [host] device(插入U盘时)"
