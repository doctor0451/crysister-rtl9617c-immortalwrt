#!/bin/bash
# File name: diy-part2.sh
# Description: After Update feeds
# 工作目录：ponwrt/

# ============================================================
# 0. .config 存在性检查 + 兜底
#    SSH 调试模式：.config 已由 menuconfig 生成，直接使用
#    非 SSH 模式：从 CONFIG_FALLBACK 拷贝
# ============================================================
if [ ! -f .config ]; then
    if [ -f "$GITHUB_WORKSPACE/${CONFIG_FALLBACK:-configs/rtl9617c.config}" ]; then
        cp "$GITHUB_WORKSPACE/${CONFIG_FALLBACK:-configs/rtl9617c.config}" .config
        echo "从 $CONFIG_FALLBACK 拷贝 .config。"
    else
        echo "错误：.config 不存在且无兜底 config。请启用 SSH 调试生成，或提交 configs/rtl9617c.config。"
        exit 1
    fi
else
    echo "检测到已有 .config（SSH 调试生成或仓库自带），直接使用。"
fi

# ============================================================
# set_config 辅助函数
# ============================================================
set_config() {
    local key="$1"
    local value="$2"
    if grep -q "^${key}=" .config; then
        sed -i "s|^${key}=.*|${key}=${value}|" .config
    elif grep -q "^# ${key} is not set" .config; then
        sed -i "s|^# ${key} is not set|${key}=${value}|" .config
    else
        echo "${key}=${value}" >> .config
    fi
}

# ============================================================
# 0.1 👈 新增：编译阶段写入中国时区默认配置
#     files/ 会在 workflow 的 Load custom configuration 阶段
#     被 mv 到 ponwrt/files，最终打进固件
# ============================================================
echo "写入中国时区默认配置..."
mkdir -p files/etc/config files/etc/uci-defaults
cat > files/etc/config/system <<'EOF'
config system
	option hostname 'ImmortalWrt'
	option timezone 'CST-8'
	option zonename 'Asia/Shanghai'
	option ttylogin '0'
	option log_size '128'
	option urandom_seed '0'
EOF

# ============================================================
# 1. plugin.txt 解析（# 开头 = 跳过）
#    luci插件：段 → 加 luci-app- 前缀
#    插件：段   → 原样
#    主题：段   → 映射常见主题名，Carbon 交给独立开关
# ============================================================
if [ "${PLUGINS_ENABLED:-true}" = "true" ]; then
    echo "插件与主题支持已启用，开始配置..."
    if [ -f "$GITHUB_WORKSPACE/plugin.txt" ]; then
        current_section=""
        while IFS= read -r line || [ -n "$line" ]; do
            line=$(echo "$line" | tr -d '\r' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
            [ -z "$line" ] && continue
            if [[ "$line" == *"luci插件："* ]]; then current_section="luci"; continue; fi
            if [[ "$line" == *"插件："* ]];     then current_section="pkg";  continue; fi
            if [[ "$line" == *"主题："* ]];     then current_section="theme"; continue; fi
            if [[ "$line" == "#"* ]]; then continue; fi

            pkg_name="$line"
            if [ "$current_section" = "theme" ]; then
                case "$pkg_name" in
                    Argon)     pkg_name="luci-theme-argon" ;;
                    Bootstrap) pkg_name="luci-theme-bootstrap" ;;
                    Carbon)    echo "Carbon 由 CARBON_THEME_ENABLED 独立控制，跳过"; continue ;;
                esac
                echo "选中主题: $pkg_name"
                set_config "CONFIG_PACKAGE_${pkg_name}" y
            elif [ "$current_section" = "luci" ]; then
                if [[ "$pkg_name" != luci-app-* ]]; then
                    pkg_name="luci-app-${pkg_name}"
                fi
                echo "选中 LuCI 插件: $pkg_name"
                set_config "CONFIG_PACKAGE_${pkg_name}" y
            elif [ "$current_section" = "pkg" ]; then
                echo "选中插件: $pkg_name"
                set_config "CONFIG_PACKAGE_${pkg_name}" y
            fi
        done < "$GITHUB_WORKSPACE/plugin.txt"
        echo "插件与主题配置完成。"
    else
        echo "未找到 plugin.txt，跳过。"
    fi
else
    echo "PLUGINS_ENABLED=false，跳过插件配置。"
fi

# ============================================================
# 2. Docker 内核支持（默认 true）
# ============================================================
if [ "${DOCKER_KERNEL_ENABLED:-true}" = "true" ]; then
    echo "Docker 内核支持已启用，开始配置..."
    set_config CONFIG_KERNEL_CGROUPS           y
    set_config CONFIG_KERNEL_NAMESPACES        y
    set_config CONFIG_KERNEL_CGROUP_DEVICE     y
    set_config CONFIG_KERNEL_MEMCG             y
    set_config CONFIG_KERNEL_CGROUP_FREEZER    y
    set_config CONFIG_KERNEL_CGROUP_PIDS       y
    set_config CONFIG_KERNEL_VETH              y
    set_config CONFIG_KERNEL_BRIDGE            y
    set_config CONFIG_KERNEL_OVERLAY_FS        y
    set_config CONFIG_KERNEL_IPVLAN            y
    for kmod in \
        kmod-veth kmod-ipt-nat kmod-ipt-nat6 kmod-ipt-physdev \
        kmod-ipt-extra kmod-nf-ipvs kmod-br-netfilter kmod-nft-compat \
        kmod-dm kmod-fs-ext4 kmod-fs-btrfs kmod-ipvlan; do
        set_config "CONFIG_PACKAGE_${kmod}" y
    done
    echo "Docker 内核支持配置完成。"
else
    echo "DOCKER_KERNEL_ENABLED=false，跳过。"
fi

# ============================================================
# 3. Docker 用户态软件（默认 false）
# ============================================================
if [ "${DOCKER_APPS_ENABLED:-false}" = "true" ]; then
    echo "Docker 用户态软件已启用，开始配置..."
    for pkg in docker dockerd docker-compose luci-app-dockerman luci-i18n-dockerman-zh-cn; do
        set_config "CONFIG_PACKAGE_${pkg}" y
    done
    echo "Docker 用户态软件配置完成。"
else
    echo "DOCKER_APPS_ENABLED=false，跳过。"
fi

# ============================================================
# 4. luci-theme-carbon（默认 true，克隆已在 diy-part1 完成）
# ============================================================
if [ "${CARBON_THEME_ENABLED:-true}" = "true" ]; then
    echo "luci-theme-carbon 已启用，选中..."
    set_config CONFIG_PACKAGE_luci-theme-carbon y
else
    echo "CARBON_THEME_ENABLED=false，跳过。"
fi

# ============================================================
# 5. 确保 Web 管理（uhttpd + LuCI）被选中
#    ImmortalWrt 25 使用 apk，uhttpd 为独立包，
#    defconfig 可能裁掉 uhttpd，导致刷机后无法进 Web
#    👈 新增中文语言包
# ============================================================
echo "确保 uhttpd 与 LuCI 必要包被选中..."
for pkg in \
    uhttpd \
    uhttpd-mod-ubus \
    luci \
    luci-base \
    luci-mod-admin-full \
    luci-mod-status \
    luci-mod-system \
    luci-mod-network \
    luci-theme-bootstrap \
    rpcd \
    rpcd-mod-file \
    rpcd-mod-luci \
    rpcd-mod-ucode \
    cgi-io \
    ucode-mod-html \
    luci-i18n-base-zh-cn \
; do
    set_config "CONFIG_PACKAGE_${pkg}" y
done
# 👈 新增：各主题/应用的中文语言包（存在则选中，不存在 defconfig 会自动忽略）
for pkg in \
    luci-i18n-argon-zh-cn \
    luci-i18n-carbon-zh-cn \
    luci-i18n-ttyd-zh-cn \
    luci-i18n-adguardhome-zh-cn \
    luci-i18n-ddns-go-zh-cn \
    luci-i18n-vlmcsd-zh-cn \
    luci-i18n-dockerman-zh-cn \
; do
    set_config "CONFIG_PACKAGE_${pkg}" y
done
echo "uhttpd 与 LuCI 必要包配置完成。"

# ============================================================
# 5.1 👈 新增：首次开机把 LuCI 语言设为中文
#     uci-defaults 脚本在首次启动 / 重置后自动执行
# ============================================================
echo "写入首次开机中文语言 uci-defaults..."
cat > files/etc/uci-defaults/99-set-default-zh-cn <<'EOF'
#!/bin/sh
uci set luci.main.lang='zh_cn'
uci commit luci
exit 0
EOF
chmod +x files/etc/uci-defaults/99-set-default-zh-cn

# ============================================================
# 说明：原第 5 段（-march=mips1 → mips32）已移除。
#       方向 A 改为 workflow 中升级 Clang 18，PE 固件保持 mips1。
# ============================================================

echo "diy-part2.sh done."
