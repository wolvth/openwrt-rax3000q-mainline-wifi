# OpenWrt mainline + WiFi for CMCC RAX3000Q / RAX3000QY

基于 **OpenWrt 官方主线**（`openwrt/openwrt`，qualcommax/ipq50xx）构建，只改 DTS 开启双频 WiFi，**内核 `.config.set` 与官方 snapshots 完全一致**，所以可直接使用官方 `apk` 源（含官方按 vermagic 分目录的 kmod 源）。

## 为什么能沿用官方 kmod 源（25.12+ apk）

自 25.12 起 apk 把 kmod 放在 `targets/<board>/kmods/<LINUX_VERSION>-<LINUX_RELEASE>-<LINUX_VERMAGIC>/packages.adb`，vermagic 必须逐字节相同。而 `include/kernel-defaults.mk` 里：

```
grep '=[ym]' $(LINUX_DIR)/.config.set | LC_ALL=C sort | md5 > $(LINUX_DIR)/.vermagic
```

`.config.set` = target 内核配置 + `CONFIG_KERNEL_*` + `package-metadata.pl kconfig` 根据**所有 `CONFIG_PACKAGE_*` 选中包**注入的 `Kernel-Config`。

因此本配方的关键约束：

- **`.config` 中不新增/删除任何 `CONFIG_PACKAGE_*`**（官方 `config.buildinfo` 原有的 6 条保持原样），`CONFIG_BUILDBOT=y` 保留；
- 只替换 `CONFIG_TARGET_*` 设备选择行（构建系统变量，不进内核 `.config.set`）；
- 只打 DTS 补丁（DTS 不进 `.config.set`）；
- `ath11k-firmware-ipq5018-qcn6122` 与 `ipq-wifi-cmcc_rax3000q` 都是**纯固件包，没有 `Kernel-Config`**，在 `DEVICE_PACKAGES` 中加入不影响 vermagic；
- Workflow 末尾硬性校验编译出的 `.vermagic` 出现在官方 `kmods/` 目录中，不一致即失败。

`zram-swap` 依赖 `kmod-zram`（会带 `CONFIG_ZRAM=m`），所以**不编进镜像**，刷机后直接从官方源 `apk add zram-swap`，由官方 kmods 源提供匹配的 kmod-zram。

## 其他改动

- `patches/001-enable-wifi-rax3000q.patch`：启用 `&q6v5_wcss` / `&wifi` / `&wifi1`，在 `0:art` 加 NVMEM caldata 单元（2.4G `0x1000`、5G `0x26800`，各 128 KiB），补齐原厂 Q6/WiFi 保留 DDR 窗口。
- 校准数据开机由 NVMEM 直读本机 ART，不依赖预置 `cal-ahb-*.bin`，sysupgrade 后不丢。
- 板级数据 `board-cmcc_rax3000q.ipq5018` / `.qcn6122` 由原厂 `wifi_fw` 分区的 `bdwlan.b24` / `bdwlan.b60` 生成，固定 commit + SHA256 校验。

## 使用

GitHub Actions 手动触发 `Build OpenWrt mainline for CMCC RAX3000Q (WiFi enabled)`：

- `openwrt_ref` 留空：跟随当期官方 snapshots（默认）；填 commit 可固定版本。

产物在 Artifacts 中，取 `*-squashfs-factory.ubi`（首次刷机）或 `*-squashfs-sysupgrade.bin`（从 OpenWrt 升级）。

## 刷机（原厂 U-Boot）

保持原厂 U-Boot / MIBIB / ART，不换引导链。PC 设 `192.168.10.19/24`，TFTP 根目录放 `factory.ubi`，串口 115200n8 进 `IPQ5018#`：

推荐直接用原厂 `flash rootfs`（自动擦 48 MiB 活动槽并按文件大小写入）：

```
tftpboot 0x44000000 <factory.ubi>
flash rootfs
reset
```

或等价的分步写法（**`0x1140000` 只是 Quens 镜像的大小，务必换成`tftpboot` 输出的 `Bytes transferred = ... (... hex)` 中的实际十六进制值**）：

```
tftpboot 0x44000000 <factory.ubi>
nand erase 0x900000 0x3000000
nand write 0x44000000 0x900000 <实际文件大小的十六进制>
reset
```

启动后默认 `192.168.10.1`，root 无密码。写回原厂 MAC（本机 ART 开头全 `ff`）：

```
uci set network.lan.macaddr='04:4F:7A:77:AF:91'
uci set network.wan.macaddr='04:4F:7A:87:AF:91'
uci commit network && /etc/init.d/network restart
apk update && apk add zram-swap luci
```

无线 MAC 按 `uci show wireless` 实际节点设 `04:4F:7A:97:AF:91`（2.4G）与 `04:4F:7A:A7:AF:91`（5G）。

## 已知风险

256 MiB 内存跑主线 ath11k 是社区组合（主线 DTS 因此默认禁用 WiFi）。本配方沿用主线 `fw-memory-mode = <1>` / `coherent_pool=2M`，装 `zram-swap` 作 OOM 缓冲。若实测 OOM 或 ath11k 崩溃，可把补丁中的 `fw-memory-mode` 改为 `<2>`、`coherent_pool=2M` 改为 `512K`（Quens 256m 分组在本机已验证），重新构建——这两项都在 DTS 中，不影响 vermagic。

## 文件说明

| 路径 | 作用 |
| --- | --- |
| `patches/001-enable-wifi-rax3000q.patch` | DTS 启用 WiFi + ART NVMEM caldata + 保留内存 |
| `config.seed` | 仅设备选择替换，不含 `CONFIG_PACKAGE_*` |
| `diy.sh` | 打补丁 + 校验原厂 BDF + 注册纯固件包 |
| `board-files/SHA256SUMS` | BDF 校验值 |
| `.github/workflows/build.yml` | Actions 构建与 vermagic 硬校验 |

## 参考

- `openwrt/openwrt@d592680`：官方 RAX3000Q/QY 支持提交
- `Sunset1014/immortalwrt-rax3000qy`：DTS 补丁与原厂 BDF 来源
- `Quens/IPQ50XX-OpenWrt-NSS`：256m 内存参数参考
