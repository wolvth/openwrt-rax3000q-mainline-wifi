#!/bin/bash
# Minimal mainline WiFi enablement for CMCC RAX3000Q / RAX3000QY.
# Run from the root of an openwrt/openwrt checkout.
set -euo pipefail

WORKSPACE="${GITHUB_WORKSPACE:-$(pwd)}"

# 1. DTS patch: enable q6v5_wcss / wifi / wifi1, add ART NVMEM caldata cells,
#    reserve the stock Q6/WiFi DDR window. DTS is not part of Linux .config.set,
#    so this does not change the kernel vermagic.
patch -p1 < "$WORKSPACE/patches/001-enable-wifi-rax3000q.patch"

# 2. Stock-derived board-2.bin files (from Sunset1014/immortalwrt-rax3000qy,
#    generated from the vendor wifi_fw BDF bdwlan.b24 / bdwlan.b60), pinned to
#    a fixed commit and verified against SHA256SUMS.
BDF_COMMIT=d4e7fa9d230e33e6248b7680cd7f556d552532c1
mkdir -p package/firmware/ipq-wifi/files
for f in board-cmcc_rax3000q.ipq5018 board-cmcc_rax3000q.qcn6122; do
    curl -fsSL "https://raw.githubusercontent.com/Sunset1014/immortalwrt-rax3000qy/${BDF_COMMIT}/board-files/${f}" \
        -o "package/firmware/ipq-wifi/files/${f}"
done
(cd package/firmware/ipq-wifi/files && sha256sum -c "$WORKSPACE/board-files/SHA256SUMS")

python3 - <<'EOF'
# Register the board file package (firmware-only: no Kernel-Config, so the
# kernel .config.set and vermagic remain identical to the official build).
path = 'package/firmware/ipq-wifi/Makefile'
s = open(path).read()
before = s
if 'cmcc_rax3000q' not in s:
    s = s.replace('\tcmcc_rm2-6 \\\n',
                  '\tcmcc_rax3000q \\\n\tcmcc_rm2-6 \\\n', 1)
    s = s.replace(
        '$(eval $(call generate-ipq-wifi-package,cmcc_mr3000d-ci,CMCC MR3000D-CI))',
        '$(eval $(call generate-ipq-wifi-package,cmcc_mr3000d-ci,CMCC MR3000D-CI))\n'
        '$(eval $(call generate-ipq-wifi-package,cmcc_rax3000q,CMCC RAX3000Q))', 1)
    if s == before:
        raise SystemExit('ERROR: ipq-wifi Makefile anchors not found')
    open(path, 'w').write(s)

# Add firmware-only packages to the device's rootfs (image-build stage; does
# not go through .config / package-metadata.pl kconfig).
path = 'target/linux/qualcommax/image/ipq50xx.mk'
s = open(path).read()
anchor = '\tDEVICE_DTS_CONFIG := config@mp02.1\n\tSOC := ipq5018\n'
assert 'define Device/cmcc_rax3000q\n' in s
start = s.index('define Device/cmcc_rax3000q\n')
end = s.index('TARGET_DEVICES += cmcc_rax3000q', start)
seg = s[start:end]
if 'ath11k-firmware-ipq5018-qcn6122' not in seg:
    assert anchor in seg, 'ipq50xx.mk cmcc_rax3000q anchors not found'
    seg = seg.replace(anchor, anchor + '\tDEVICE_PACKAGES := ath11k-firmware-ipq5018-qcn6122 ipq-wifi-cmcc_rax3000q\n', 1)
    s = s[:start] + seg + s[end:]
    open(path, 'w').write(s)
EOF

grep -n 'cmcc_rax3000q' package/firmware/ipq-wifi/Makefile
grep -A9 'define Device/cmcc_rax3000q' target/linux/qualcommax/image/ipq50xx.mk
