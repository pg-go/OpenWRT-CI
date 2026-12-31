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

#首启定制（主机名按机型 / LAN 172.16.5.1 / EasyTier 配置 / WIFI 启用）
mkdir -p ./files/etc/uci-defaults
cp -f "$GITHUB_WORKSPACE/Scripts/97-custom-init" ./files/etc/uci-defaults/97-custom-init
chmod +x ./files/etc/uci-defaults/97-custom-init
