#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 VIKINGYFY

#安装和更新软件包
UPDATE_PACKAGE() {
	local PKG_NAME=$1
	local PKG_REPO=$2
	local PKG_BRANCH=$3
	local PKG_SPECIAL=$4
	local PKG_LIST=("$PKG_NAME" $5)  # 第5个参数为自定义名称列表
	local REPO_NAME=${PKG_REPO#*/}
	local REPO_PATH="./package/$REPO_NAME"

	echo " "

	# 删除本地可能存在的不同名称的软件包
	for NAME in "${PKG_LIST[@]}"; do
		# 查找匹配的目录
		echo "Search directory: $NAME"
		local FOUND_DIRS=$(find ./feeds/luci/ ./feeds/packages/ -maxdepth 3 -type d -iname "*$NAME*" 2>/dev/null)

		# 删除找到的目录
		if [ -n "$FOUND_DIRS" ]; then
			while read -r DIR; do
				rm -rf "$DIR"
				echo "Delete directory: $DIR"
			done <<< "$FOUND_DIRS"
		else
			echo "Not fonud directory: $NAME"
		fi
	done

	# 克隆 GitHub 仓库
	git clone --depth=1 --single-branch --branch $PKG_BRANCH "https://github.com/$PKG_REPO.git" $REPO_PATH

	# 处理克隆的仓库
	if [[ "$PKG_SPECIAL" == "pkg" ]]; then
		find $REPO_PATH/*/ -maxdepth 3 -type d -iname "*$PKG_NAME*" -prune -exec cp -rf {} ./package \;
		rm -rf $REPO_PATH
	fi
}

# 调用示例
# UPDATE_PACKAGE "OpenAppFilter" "destan19/OpenAppFilter" "master" "" "custom_name1 custom_name2"
# UPDATE_PACKAGE "open-app-filter" "destan19/OpenAppFilter" "master" "" "luci-app-appfilter oaf" 这样会把原有的open-app-filter，luci-app-appfilter，oaf相关组件删除，不会出现coremark错误。

# UPDATE_PACKAGE "包名" "项目地址" "项目分支" "pkg，可选，从大杂烩中单独提取包名插件"
#主题 aurora（vantage 已删除）
UPDATE_PACKAGE "aurora" "eamonxg/luci-theme-aurora" "master"
UPDATE_PACKAGE "aurora-config" "eamonxg/luci-app-aurora-config" "master"

#内置插件：Momo / EasyTier / natmap
UPDATE_PACKAGE "momo" "nikkinikki-org/OpenWrt-momo" "main"
UPDATE_PACKAGE "easytier" "EasyTier/luci-app-easytier" "main"
UPDATE_PACKAGE "natmap" "muink/openwrt-natmap" "master"
UPDATE_PACKAGE "stuntman" "muink/openwrt-stuntman" "master"
UPDATE_PACKAGE "luci-app-natmap" "muink/luci-app-natmap" "master"

#NetPath（自有仓库，包在子目录 luci-app-netpath 里，单独拷入）
echo " "
echo "Clone netpath: pg-go/luci-app-netpath"
rm -rf ./package/luci-app-netpath /tmp/luci-app-netpath-src
git clone --depth=1 --single-branch --branch main "https://github.com/pg-go/luci-app-netpath.git" /tmp/luci-app-netpath-src
cp -rf /tmp/luci-app-netpath-src/luci-app-netpath ./package/
rm -rf /tmp/luci-app-netpath-src
[ -f ./package/luci-app-netpath/Makefile ] || { echo "netpath copy failed!"; exit 1; }
echo "netpath has been installed!"

#devicemanager（自有仓库，后端与 LuCI 包都在子目录里，单独拷入）
echo " "
echo "Clone devicemanager: pg-go/luci-app-devicemanager"
rm -rf ./package/devicemanager ./package/luci-app-devicemanager /tmp/luci-app-devicemanager-src
git clone --depth=1 --single-branch --branch main "https://github.com/pg-go/luci-app-devicemanager.git" /tmp/luci-app-devicemanager-src
cp -rf /tmp/luci-app-devicemanager-src/devicemanager /tmp/luci-app-devicemanager-src/luci-app-devicemanager ./package/
rm -rf /tmp/luci-app-devicemanager-src
[ -f ./package/devicemanager/Makefile ] && [ -f ./package/luci-app-devicemanager/Makefile ] || { echo "devicemanager copy failed!"; exit 1; }
echo "devicemanager has been installed!"

#sing-box 自动跟最新正式版（查 GitHub API 改 feed 包版本+哈希，失败回退 feed 版本）
UPDATE_SINGBOX_LATEST() {
	local SB_MK="./feeds/packages/net/sing-box/Makefile"
	[ -f "$SB_MK" ] || { echo "sing-box Makefile not found, skip"; return 0; }
	local CUR_VER LATEST_VER NEW_HASH AUTH=()
	[ -n "$GITHUB_TOKEN" ] && AUTH=(-H "Authorization: Bearer $GITHUB_TOKEN")
	CUR_VER=$(grep -Po '^PKG_VERSION:=\K.*' "$SB_MK" | head -1)
	LATEST_VER=$(curl -sfL "${AUTH[@]}" "https://api.github.com/repos/SagerNet/sing-box/releases/latest" | jq -r '.tag_name // empty' | sed 's/^v//')
	if ! echo "$LATEST_VER" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+$'; then
		echo "sing-box latest version query failed, keep feed version $CUR_VER"
		return 0
	fi
	if [ "$LATEST_VER" = "$CUR_VER" ]; then
		echo "sing-box already latest: $CUR_VER"
		return 0
	fi
	NEW_HASH=$(curl -sfL "https://codeload.github.com/SagerNet/sing-box/tar.gz/v$LATEST_VER" | sha256sum | cut -d ' ' -f 1)
	if ! echo "$NEW_HASH" | grep -qE '^[0-9a-f]{64}$'; then
		echo "sing-box $LATEST_VER tarball download failed, keep feed version $CUR_VER"
		return 0
	fi
	sed -i "s/^PKG_VERSION:=.*/PKG_VERSION:=$LATEST_VER/" "$SB_MK"
	sed -i "s/^PKG_HASH:=.*/PKG_HASH:=$NEW_HASH/" "$SB_MK"
	echo "sing-box updated: $CUR_VER -> $LATEST_VER"
}
UPDATE_SINGBOX_LATEST

# Migrate both imported packages and the real feed directories behind package/feeds.
MIGRATE_RUST_PACKAGE_HELPERS() {
	local makefile
	while IFS= read -r -d '' makefile; do
		if grep -Fq 'feeds/packages/lang/rust/rust-package.mk' "$makefile"; then
			# Dynamic Rust binaries also need the target libstd package.
			sed -i "s/\$(RUST_ARCH_DEPENDS)/\$(RUST_PKG_DEPENDS)/g" "$makefile"
			# In-tree sources with a lockfile but no vendor tree need registry access.
			if [[ -f ${makefile%/*}/src/Cargo.lock && ! -d ${makefile%/*}/src/vendor ]] && ! grep -q '^CARGO_PKG_ARGS' "$makefile"; then
				sed -i '/^include .*rust-package\.mk$/a CARGO_PKG_ARGS:=--locked' "$makefile"
			fi
		fi
		sed -i \
			-e "s|\$(TOPDIR)/feeds/packages/lang/rust/rust-package.mk|\$(TOPDIR)/include/rust-package.mk|g" \
			-e "s|\$(TOPDIR)/feeds/packages/lang/rust/rust-host-build.mk|\$(TOPDIR)/include/rust-host-build.mk|g" \
			-e "s|\$(TOPDIR)/feeds/packages/lang/rust/rust-values.mk|\$(TOPDIR)/include/rust-values.mk|g" \
			-e '/^PKG_BUILD_DEPENDS:=rust\/host$/d' \
			-e 's|^PKG_BUILD_DEPENDS:=rust/host[[:blank:]]\+|PKG_BUILD_DEPENDS:=|' \
			"$makefile"
	done < <(find ./package ./feeds -type f -name Makefile -exec grep -lZF \
		-e 'feeds/packages/lang/rust/' -e 'PKG_BUILD_DEPENDS:=rust/host' {} +)
}
MIGRATE_RUST_PACKAGE_HELPERS

#引入私有扩展脚本
if [ -f "$GITHUB_WORKSPACE/Scripts/PRIVATE.sh" ]; then
	source "$GITHUB_WORKSPACE/Scripts/PRIVATE.sh"
fi
