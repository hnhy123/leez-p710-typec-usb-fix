# Leez P710 (RK3399) Type-C 接口无法识别外设/u盘修复 — Armbian Device Tree 补丁

> **Fix Type-C USB host on Leez P710 running Armbian (mainline kernel)** —
> the upstream `rk3399-leez-p710.dts` is missing the FUSB302 Type-C controller
> wiring and ships a VBUS regulator quirk that blocks TCPM role switching.
> This repo ships a ready-made patched DTB + the DT source + install script.

## 问题 / Problem

Armbian(主线内核 6.18.56-current-rockchip64 及更早)下,LeeZ P710 的 Type-C 口
无法识别 U盘 / 任何 USB 设备,而刷 Android 固件时一切正常。

dmesg 里完全没有 Type-C 相关日志,`/sys/class/typec` 为空,端口永远停在
device/sink 角色。

## 根因 / Root cause(两层)

主线内核 `rk3399-leez-p710.dts` 对 Type-C 口是"半成品":

1. **缺 FUSB302(Type-C 检测芯片)节点和 role-switch 接线**
   - 板上硬件:Type-C ↔ i2c4(`i2c@ff3d0000`)0x22 的 `fcs,fusb302`,
     中断 GPIO1_A2,VBUS 5V 输出使能 GPIO2_A2
     (从 Android 固件 chestnut dtb 核实,见 `chestnut-android.dts` 参考)
   - 主线 dts 写了 `dr_mode = "otg"`,但没有 fusb302、没有 `usb-role-switch`、
     没有 endpoint → dwc3 没有任何角色切换机制,Type-C 永远是 device/sink,
     U盘(host 设备)永远枚举不出来。

2. **`vcc5v0_host3` 的 `regulator-always-on` 卡死 TCPM(深坑)**
   - 主线 dts 把 GPIO2_A2 控制的 VBUS 5V 稳压器设成 always-on → VBUS 常开
   - TCPM(fusb302)在 VBUS 已存在时**拒绝进入 Source 角色检测**
     (认为总线上已有电,避免 VBUS 冲突)→ 端口永远卡在 sink 态
   - 现象:插 U盘 零反应、orientation=unknown、无任何内核事件
   - 只补 fusb302 而不去掉 always-on,依然不识别 —— 这是这个修复的关键一步

## 修复内容 / What this fix does

对设备树做了 3 处修改(见 `rk3399-leez-p710-fixed.dts`,对照 `rk3399-leez-p710.dtb.orig`):

1. `i2c@ff3d0000`(i2c4)下新增 `fcs,fusb302` 节点:
   - `reg = <0x22>`,`interrupt-parent/gpio1`,`interrupts = <2 IRQ_TYPE_LEVEL_LOW>`
   - pinctrl `fusb0_int`(GPIO1_A2 pull-up,新增于 pinctrl `usb2` 组)
   - `vbus-supply = <&vcc5v0_host3>`
   - `usb-c-connector` 子节点(usb role-switch endpoint)
2. `usb@fe800000/usb@fe800000`(dwc3_0)增加 `usb-role-switch` + `port` endpoint
   与 connector 双向对接
3. **删除 `regulator-vcc5v0-host3` 的 `regulator-always-on`**
   (VBUS 改由 TCPM 在进入 host 角色时动态输出 5V)

## 已验证 / Verified

- Armbian `6.18.56-current-rockchip64`(2026-11 版本)
- `data_role = [host]`、CC 检测/orientation 正常
- Type-C 口 USB3.0 SuperSpeed 枚举成功:VIA Hub、Alcor U盘、
  Lexar RW330 读卡器、RTL8153 千兆网卡
- 正反插都能识别(orientation 自动翻转)
- 接 PC 时自动切 device(OTG)模式仍可用

## 使用方法 / Install

### 场景 A:重新烧写固件后(设备端一键安装)

烧写完 Armbian、连上网络后,在**设备上**执行:

```bash
wget -qO install.sh https://raw.githubusercontent.com/hnhy123/leez-p710-typec-usb-fix/main/install.sh
bash install.sh
```

脚本会自动定位 dtb、从本仓库下载修复版、md5 校验、备份原版、替换并提示重启。
若设备无法直连 GitHub,在 PC 上下载 `rk3399-leez-p710-fixed.dtb` 后
scp 到设备,改用本地文件模式:`bash install.sh ./rk3399-leez-p710-fixed.dtb`
(支持 `DRYRUN=1` 先检查不写入)。

### 场景 B:从另一台电脑推送

```bash
./reapply_dtb_fix.sh <设备IP>
```

或手动:

```bash
scp rk3399-leez-p710-fixed.dtb root@<设备IP>:/root/
# 设备上
D=$(ls -d /boot/dtb-*/rockchip/rk3399-leez-p710.dtb | head -1)
cp -a "$D" "$D.orig"        # 备份原版
cp /root/rk3399-leez-p710-fixed.dtb "$D"
sync && reboot
# 重启后验证
cat /sys/class/typec/port0/data_role     # 插U盘时应变为 [host] device
```

## 文件说明 / Files

| 文件 | 说明 |
|---|---|
| `rk3399-leez-p710-fixed.dtb` | 修复版 dtb(md5 `f84c3c5c193da184e418c7ffc0a47105`) |
| `rk3399-leez-p710-fixed.dts` | 修复版 dts 源码(由 dtb 反编译,带数值 phandle) |
| `rk3399-leez-p710.dtb.orig`  | Armbian 原版 dtb(对比/回滚用,md5 `b8ab9f4b…`) |
| `reapply_dtb_fix.sh`         | 一键安装脚本(自动备份原文件) |
| `chestnut-android.dts`       | Android 固件里的 DTB 反编译参考(硬件接线权威来源) |

## ⚠️ 内核升级后需要重刷

`apt upgrade` 更新内核会生成新的 dtb 目录并覆盖本修复,重新执行
`reapply_dtb_fix.sh` 即可。若新内核的设备树基线有变化,建议对新的
`rk3399-leez-p710.dtb` 反编译后按上面 3 处修改重新打补丁。

## 其他系统 / Other OS

- **刷了飞牛OS(fnOS)?** fnOS 精简内核(`6.18.18-trim`)上本 dtb **不适用**
  (其 inno-usb2 OTG 状态机与 VBUS 时序不同,需 `dr_mode=host` 方案),
  请使用专门的 fnOS 仓库:[leez-p710-fnos](https://github.com/hnhy123/leez-p710-fnos)
  —— 含 Type-C 修复 + 板载 WiFi (AP6256/BCM43456) 驱动模块与固件,一键安装。

## 局限 / Limitations

- 本修复打通的是 **USB 数据(host + device)**,不含 Type-C 视频输出
  (DP Alt Mode 需要 cdn-dp + extcon 桥,主线缺失该链路,见讨论)。
- HDMI 输出不受影响,正常可用。

## 参考 / References

- 诊断思路:对比 Android 固件 DTB(chestnut)与主线 DTB 的 USB/Type-C 节点差异
- 内核驱动栈:`fcs,fusb302`(TCPM)→ `usb-role-switch` → `snps,dwc3` otg
- 同类问题出现在所有"主线 dts 缺 Type-C wiring"的 RK3399 板子上

## License

GPL-2.0(设备树源码源自 Linux 内核,遵循内核许可)
