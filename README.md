# OpenWrt mainline + WiFi for CMCC RAX3000Q / RAX3000QY

基于 **OpenWrt 官方主线**（`openwrt/openwrt`，qualcommax/ipq50xx）构建，仅做最小改动开启双频 WiFi，**保持内核配置与官方 snapshots 完全一致**，因此编译产物可直接使用官方 `apk` 软件源（含官方 kmod 源）。

## 设计原则

1. **紧跟主线**：每次 Actions 构建读取官方 `version.buildinfo` / `config.buildinfo` / `feeds.buildinfo`，checkout 对应 commit 并锁定 feeds；不 fork 整棵源码树。
2. **只改 DTS**：`patches/001-enable-wifi-rax3000q.patch` 仅启用 `&q6v5_wcss` / `&wifi` / `&wifi1`，在 `0:art` 分区加 NVMEM caldata 单元（2.4G `0x1000`、5G `0x26800`，各 128 KiB），并补齐原厂 Q6/WiFi 保留 DDR 窗口。
3. **校准数据来自本机 ART**：开机由 NVMEM 直读，不再依赖预置的 `cal-ahb-*.bin`，sysupgrade 后也不会丢失。
4. **板级数据来自原厂 BDF**：`board-cmcc_rax3000q.ipq5018` / `.qcn6122` 由原厂 `wifi_fw` 分区的 `bdwlan.b24` / `bdwlan.b60` 生成，固定 commit + SHA256 校验后注册为 `ipq-wifi-cmcc_rax3000q`。
5. **vermagic 对齐**：`.config` 以官方 `config.buildinfo` 为基底，只增删设备/用户包选项，不动任何内核符号；构建末尾自动校验 `kmod-ath11k` 的 vermagic 存在于官方 `kmods/` 目录。

## 使用

在 GitHub Actions 手动触发 `Build OpenWrt mainline for CMCC RAX3000Q (WiFi enabled)`：

- 留空 `openwrt_ref`：自动跟随当期官方 snapshots（默认）。
- 填 commit hash：固定到某次主线构建。

产物在 Artifacts 中，取 `*-squashfs-factory.ubi`（首次刷机）或 `*-squashfs-sysupgrade.bin`（从 OpenWrt 升级）。

## 刷机（原厂 U-Boot）

机器保持原厂 U-Boot / MIBIB / ART，不换引导链。PC 设 `192.168.10.19/24`，TFTP 根目录放 `factory.ubi`，串口 115200n8 进 `IPQ5018#`：

```
tftpboot 0x44000000 <factory.ubi>
flash rootfs
reset
```

或等价的分步写法：

```
tftpboot 0x44000000 <factory.ubi>
nand erase 0x900000 0x3000000
nand write 0x44000000 0x900000 0x1140000
reset
```

启动后默认 `192.168.10.1`，root 无密码。因本机 ART 开头全 `ff`（MAC 无效），需写回：

```
uci set network.lan.macaddr='04:4F:7A:77:AF:91'
uci set network.wan.macaddr='04:4F:7A:87:AF:91'
uci commit network && /etc/init.d/network restart
```

无线 MAC 按 `uci show wireless` 的实际节点设 `04:4F:7A:97:AF:91`（2.4G）与 `04:4F:7A:A7:AF:91`（5G）。

## 已知风险

256 MiB 内存跑主线 ath11k 是社区组合（主线 DTS 因此默认禁用 WiFi）。本配方加了 `zram-swap`，并沿用主线 `fw-memory-mode = <1>` / `coherent_pool=2M`。若实测出现 OOM 或 ath11k 崩溃，可把 `patches/001-enable-wifi-rax3000q.patch` 中的 `fw-memory-mode` 改为 `<2>`，并把 `chosen.bootargs-append` 的 `coherent_pool=2M` 改为 `512K`（Quens 256m 分组在本机已验证的组合），再重新构建。

## 文件说明

| 路径 | 作用 |
| --- | --- |
| `patches/001-enable-wifi-rax3000q.patch` | DTS 启用 WiFi + ART NVMEM caldata + 保留内存 |
| `config.seed` | 在官方 `config.buildinfo` 之上追加的设备/用户包选项 |
| `diy.sh` | 打补丁 + 下载校验原厂 BDF + 注册 `ipq-wifi-cmcc_rax3000q` |
| `board-files/SHA256SUMS` | BDF 文件校验值 |
| `.github/workflows/build.yml` | Actions 构建与 vermagic 校验 |

## 参考

- `openwrt/openwrt@d592680`：官方 RAX3000Q/QY 支持提交
- `Sunset1014/immortalwrt-rax3000qy`：DTS 补丁与原厂 BDF 来源
- `Quens/IPQ50XX-OpenWrt-NSS`：256m 内存参数参考
