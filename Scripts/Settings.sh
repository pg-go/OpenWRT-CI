#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 VIKINGYFY

#移除luci-app-attendedsysupgrade
find ./feeds/luci/collections/ -type f -name "Makefile" -exec sed -i "/attendedsysupgrade/d" {} +
#修改默认主题
find ./feeds/luci/collections/ -type f -name "Makefile" -exec sed -i "s/luci-theme-bootstrap/luci-theme-$WRT_THEME/g" {} +
#修改immortalwrt.lan关联IP
find ./feeds/luci/modules/luci-mod-system/ -type f -name "flash.js" -exec sed -i "s/192\.168\.[0-9]*\.[0-9]*/$WRT_IP/g" {} +
#添加编译日期标识
find ./feeds/luci/modules/luci-mod-status/ -type f -name "10_system.js" -exec sed -i "s/(\(luciversion || ''\))/(\1) + (' \/ $WRT_MARK-$WRT_DATE')/g" {} +

#修改默认WIFI账号密码
WIFI_UC="./package/network/config/wifi-scripts/files/lib/wifi/mac80211.uc"
ROUTER_TOOL="./package/viking/luci-app-router-tool/root/etc/config/router-tool"
for file in "$ROUTER_TOOL" "$WIFI_UC"; do
	[ -f "$file" ] && sed -i "s/ssid '.*'/ssid '$WRT_SSID'/g; s/key '.*'/key '$WRT_WORD'/g" "$file"
done

CFG_FILE="./package/base-files/files/bin/config_generate"
#修改默认IP地址
sed -i "s/192\.168\.[0-9]*\.[0-9]*/$WRT_IP/g" $CFG_FILE
#修改默认主机名
sed -i "s/hostname='.*'/hostname='$WRT_NAME'/g" $CFG_FILE

#配置文件修改
echo "CONFIG_PACKAGE_luci=y" >> ./.config
echo "CONFIG_LUCI_LANG_zh_Hans=y" >> ./.config
echo "CONFIG_PACKAGE_luci-theme-$WRT_THEME=y" >> ./.config
echo "CONFIG_PACKAGE_luci-app-$WRT_THEME-config=y" >> ./.config

#引入私有扩展配置
if [ -f "$GITHUB_WORKSPACE/Config/PRIVATE.txt" ]; then
	echo "Applying private configurations from PRIVATE.txt..."
	cat $GITHUB_WORKSPACE/Config/PRIVATE.txt >> ./.config
fi

#手动调整的插件
if [ -n "$WRT_PACKAGE" ]; then
	echo -e "$WRT_PACKAGE" >> ./.config
fi

#高通平台调整
DTS_PATH="./target/linux/qualcommax/dts/"
if [[ "${WRT_TARGET^^}" == *"QUALCOMMAX"* ]]; then
	#无WIFI配置调整Q6大小
	if [[ "$WRT_WIFI" == "WIFI-NO" ]]; then
		find $DTS_PATH -type f ! -iname '*nowifi*' -exec sed -i 's/ipq\(6018\|8074\).dtsi/ipq\1-nowifi.dtsi/g' {} +
		echo "qualcommax set up nowifi successfully!"
	fi
fi

#WIFI 默认名按频段：2.4G=$WRT_SSID、5G=${WRT_SSID}_5G，密码取 WRT_WORD
#（上游 mac80211.uc 按 主机名-频段后缀 拼 SSID、默认密码 12345678，这里定点改）
if [ -f "$WIFI_UC" ]; then
	python3 - "$WIFI_UC" "$WRT_SSID" <<'PYEOF'
import sys, pathlib
p = pathlib.Path(sys.argv[1]); ssid = sys.argv[2]; s = p.read_text()
old = "\t\treturn substr(hostname, 0, size) + '-' + suffix;"
new = "\t\tif (band == '2G') return '%s';\n\t\tif (band == '5G') return '%s_5G';\n" % (ssid, ssid) + old
assert old in s, 'mac80211.uc SSID anchor not found'
p.write_text(s.replace(old, new))
print('wifi ssid patched: %s / %s_5G' % (ssid, ssid))
PYEOF
	sed -i "s/'12345678'/'$WRT_WORD'/g" "$WIFI_UC"
fi

#NX30 Pro(915) ubi 扩到 112M：与 hanwckf U-Boot 128m layout 一致（ubi@0x580000 大小 0x7000000，
#删原厂 pdt_data/pdt_data_1/exp/plugin 四个分区，末尾 8M NMBM 不动），镜像上限 110592k
NX30_DTS="./target/linux/mediatek/dts/mt7981b-h3c-magic-nx30-pro-ubootmod.dts"
NX30_MK="./target/linux/mediatek/image/filogic.mk"
if [ -f "$NX30_DTS" ] && [ -f "$NX30_MK" ]; then
	python3 - "$NX30_DTS" "$NX30_MK" <<'PYEOF'
import sys, pathlib, re
dts = pathlib.Path(sys.argv[1]); s = dts.read_text()
assert 'reg = <0x0580000 0x4000000>;' in s, 'nx30 ubi anchor not found'
s = s.replace('reg = <0x0580000 0x4000000>;', 'reg = <0x0580000 0x7000000>;')
for label in ('pdt_data', 'pdt_data_1', 'exp', 'plugin'):
    pat = re.compile(r'\n(?:\t\t\t/\* yaffs partition \*/\n)?\t\t\tpartition@[0-9a-f]+ \{\n\t\t\t\tlabel = "%s";\n\t\t\t\treg = <[^>]+>;\n\t\t\t\tread-only;\n\t\t\t\};' % label)
    s2 = pat.sub('', s)
    assert s2 != s, 'nx30 partition %s not removed' % label
    s = s2
dts.write_text(s)
mk = pathlib.Path(sys.argv[2]); s = mk.read_text()
i = s.index('define Device/h3c_magic-nx30-pro-ubootmod')
j = s.index('endef', i)
seg = s[i:j]
assert 'IMAGE_SIZE := 65536k' in seg, 'nx30 IMAGE_SIZE anchor not found'
s = s[:i] + seg.replace('IMAGE_SIZE := 65536k', 'IMAGE_SIZE := 110592k') + s[j:]
mk.write_text(s)
print('nx30pro ubi patched to 112M, IMAGE_SIZE 110592k')
PYEOF
fi

#首启定制（主机名按机型 / LAN 172.16.5.1 / EasyTier 配置 / WIFI 启用）
mkdir -p ./files/etc/uci-defaults
cp -f "$GITHUB_WORKSPACE/Scripts/97-custom-init" ./files/etc/uci-defaults/97-custom-init
chmod +x ./files/etc/uci-defaults/97-custom-init
