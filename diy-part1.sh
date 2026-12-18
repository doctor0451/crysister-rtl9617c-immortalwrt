#!/bin/bash
# File name: diy-part1.sh
# Description: Before Update feeds
# 工作目录：ponwrt/

# ============================================================
# 1. luci-theme-carbon 克隆（受 CARBON_THEME_ENABLED 控制）
# ============================================================
if [ "${CARBON_THEME_ENABLED:-true}" = "true" ]; then
    if [ ! -d "package/luci-theme-carbon" ]; then
        git clone --depth=1 https://github.com/mrjoechen/luci-theme-carbon.git package/luci-theme-carbon
    else
        echo "package/luci-theme-carbon already exists, skip clone."
    fi
else
    echo "CARBON_THEME_ENABLED=false，跳过 luci-theme-carbon 克隆。"
fi

echo "diy-part1.sh done."
