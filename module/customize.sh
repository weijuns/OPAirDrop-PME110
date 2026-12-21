#!/system/bin/sh
# SPDX-License-Identifier: GPL-3.0-only
ui_print "- OPAirDrop PME110 · weijuns"
ui_print "- 感谢 TimelessU / Weverses、34306、fei-ke"
[ "$BOOTMODE" = true ] || abort "请在已启动的 Android 中通过 KernelSU 安装"
MODDIR=$MODPATH
. "$MODPATH/bin/common.sh"
compatible || abort "仅支持已验证的 PME110 / MT6993 精确内核"
(cd "$MODPATH" && sha256sum -c SHA256SUMS >/dev/null) || abort "安装包校验失败"
[ -f /data/adb/lspd/config/modules_config.db ] || abort "需要已初始化的 LSPosed"

# Full release ZIPs bundle the verified Mosey 90343 priv-app and MTK runtime files
# so fresh devices do not need to prepare /data/moapp or Mosey manually.
BUNDLED_MOSEY_DIR="$MODPATH/system/system_ext/priv-app/MoseyApp"
BUNDLED_RUNTIME="$MODPATH/runtime"
BUNDLED_TARGET=${BUNDLED_MOSEY:-90343}
if [ "$EXPECTED_MOSEY" = 60715 ] && [ -f "$BUNDLED_MOSEY_DIR/base.apk" ] && [ -f "$BUNDLED_RUNTIME/mosey_server" ]; then
    check_hash "$BUNDLED_RUNTIME/mosey_server" "$DAEMON_SHA" || abort "内置 MTK 原厂服务校验失败"
    check_hash "$BUNDLED_RUNTIME/lib64/libmosey_daemon_ffi.so" "$FFI_SHA" || abort "内置 MTK FFI 校验失败"
    if ! check_hash /data/moapp/mosey_server "$DAEMON_SHA" || ! check_hash /data/moapp/lib64/libmosey_daemon_ffi.so "$FFI_SHA"; then
        if ! pidof mosey_server >/dev/null 2>&1; then
            mkdir -p /data/moapp/lib64
            cp "$BUNDLED_RUNTIME/mosey_server" /data/moapp/mosey_server || abort "安装原厂服务失败"
            cp "$BUNDLED_RUNTIME/lib64/libmosey_daemon_ffi.so" /data/moapp/lib64/ || abort "安装 FFI 失败"
            chmod 0755 /data/moapp/mosey_server
            chmod 0644 /data/moapp/lib64/libmosey_daemon_ffi.so
            ui_print "- 已自动安装内置 MTK 原厂服务到 /data/moapp"
        fi
    fi
    cur_mosey=$(active_mosey_version)
    if [ "$cur_mosey" != "$BUNDLED_TARGET" ]; then
        if [ -n "$cur_mosey" ] && ! mosey_version_supported "$cur_mosey"; then
            ui_print "- 检测到未支持的 Mosey ${cur_mosey}，尝试回退 Play 商店更新..."
            /system/bin/pm uninstall-system-updates com.google.android.mosey >> "$STATE/mosey-install.log" 2>&1 || true
        fi
        ui_print "- 正在安装内置 Mosey ${BUNDLED_TARGET}..."
        if /system/bin/pm install-multiple -r -d --user 0 "$BUNDLED_MOSEY_DIR"/*.apk >> "$STATE/mosey-install.log" 2>&1; then
            ui_print "- 已安装内置 Mosey ${BUNDLED_TARGET}"
        else
            ui_print "- 警告：Mosey 安装命令失败，将依赖系统特权层挂载生效"
        fi
    fi
    if [ -d "$MODPATH/privapp" ]; then
        cp -R "$MODPATH/privapp/." "$MODPATH/system/" || ui_print "- 警告：权限白名单复制失败"
    fi
fi

if [ ! -f "$BUNDLED_MOSEY_DIR/base.apk" ] || [ "$EXPECTED_MOSEY" != 60715 ]; then
    /system/bin/pm path com.google.android.mosey >/dev/null 2>&1 || abort "缺少已初始化的 Mosey；请先按 README 准备设备"
    active_version=$(active_mosey_version)
    if [ "$EXPECTED_MOSEY" = 60715 ]; then
        case "$active_version" in
            "$EXPECTED_MOSEY"|"$BUNDLED_TARGET") ;;
            *) abort "当前生效的 Mosey 为 ${active_version:-未知}，需要已验证的 $EXPECTED_MOSEY 或 $BUNDLED_TARGET" ;;
        esac
    else
        [ "$active_version" = "$EXPECTED_MOSEY" ] || abort "当前生效的 Mosey 为 ${active_version:-未知}，需要已验证的 $EXPECTED_MOSEY"
    fi
fi

# Mosey is an existing system application. Validate its installed files without
# importing or shadowing the vendor app in this module.
if [ -d /product/priv-app/MoseyApp ]; then
    MOSEY_APK=/product/priv-app/MoseyApp
    check_hash "$MOSEY_APK/base.apk" ac3b59b776570aa673aed462bd7dbb08cc1486adea5f5f884f848230ddf6a4be || abort "Mosey 系统 APK 与已验证版本不符"
    for part in base.apk split_config.arm64_v8a.apk split_config.en.apk split_config.xxhdpi.apk; do
        [ -f "$MOSEY_APK/$part" ] || abort "Mosey 分包不完整：$part"
    done
    check_hash "$MOSEY_APK/split_config.arm64_v8a.apk" cd2213488b5fa107966755c3dfcb435c85a06d94549c7965a83d5bca5932b49c || abort "arm64 分包校验失败"
    check_hash "$MOSEY_APK/split_config.en.apk" 1170711ad580850869de8e52934b2331abb3ab6fd08dceb84ac986c0daf93b5f || abort "语言分包校验失败"
    check_hash "$MOSEY_APK/split_config.xxhdpi.apk" a1a1f058353547ec199888124e58bbc1821a0634076effe82937a6c06a59babd || abort "资源分包校验失败"
fi
if [ ! -f "$BUNDLED_RUNTIME/mosey_server" ] || [ "$EXPECTED_MOSEY" != 60715 ]; then
    check_hash /data/moapp/mosey_server "$DAEMON_SHA" || abort "缺少已验证的 MTK 原厂服务；不会回退到旧 vivo 服务"
    check_hash /data/moapp/lib64/libmosey_daemon_ffi.so "$FFI_SHA" || abort "MTK FFI 校验失败"
fi
BACKUP=$(cat "$STATE/latest-backup" 2>/dev/null)
case "$BACKUP" in "$STATE"/backups/*) ;; *) BACKUP=;; esac
if [ -z "$BACKUP" ] || [ ! -f "$BACKUP/backup-complete" ]; then
    BACKUP="$STATE/backups/$(date +%Y%m%d-%H%M%S)-$$"
    mkdir -p "$BACKUP"
    chmod 0700 "$BACKUP"
    for id in com.fei_ke.unlockcngms mosey_pme110 mosey_stack_pme110; do
        if [ -d "/data/adb/modules/$id" ]; then
            cp -a "/data/adb/modules/$id" "$BACKUP/" || abort "备份失败：$id"
        fi
    done
    current_bridge=$(/system/bin/pm path com.tlsu.oshareairdrop 2>/dev/null | sed -n 's/^package://p' | head -n 1)
    if [ -n "$current_bridge" ] && [ -f "$current_bridge" ]; then
        cp "$current_bridge" "$BACKUP/bridge.apk" || abort "桥接备份失败"
    fi
    touch "$BACKUP/backup-complete"
fi
if [ ! -f "$BUNDLED_RUNTIME/mosey_server" ] || [ "$EXPECTED_MOSEY" != 60715 ]; then
    mkdir -p "$MODPATH/runtime/lib64"
    cp /data/moapp/mosey_server "$MODPATH/runtime/mosey_server" || abort "导入原厂服务失败"
    cp /data/moapp/lib64/libmosey_daemon_ffi.so "$MODPATH/runtime/lib64/" || abort "导入 FFI 失败"
fi
# Preserve GMS policy by regenerating copies of known configuration files only.
sh "$MODPATH/bin/gms.sh" prepare "$MODPATH" || abort "GMS 配置准备失败"
# Soft reboots drop the earlier privileged mount of Mosey, which downgrades it to a
# plain user app (no BLUETOOTH_PRIVILEGED / NETWORK_FACTORY -> no discovery, no mosey0).
# When no system copy exists, stage the already-installed Mosey APKs from this device
# as a priv-app overlay. Only local files are used; nothing is downloaded or bundled.
if [ ! -f "$BUNDLED_MOSEY_DIR/base.apk" ] && [ ! -d /product/priv-app/MoseyApp ] && [ ! -d /system_ext/priv-app/MoseyApp ]; then
    mosey_base=$(/system/bin/pm path com.google.android.mosey 2>/dev/null | sed -n 's/^package://p' | head -n 1)
    mosey_dir=${mosey_base%/*}
    if [ -n "$mosey_base" ] && [ -f "$mosey_base" ]; then
        mkdir -p "$MODPATH/system/system_ext/priv-app/MoseyApp"
        cp -R "$MODPATH/privapp/." "$MODPATH/system/" || ui_print "- 警告：权限白名单复制失败"
        cp "$mosey_dir"/*.apk "$MODPATH/system/system_ext/priv-app/MoseyApp/" &&
            ui_print "- 已从本机已安装的 Mosey 生成系统特权层，软重启后不再丢失权限" ||
            ui_print "- 警告：Mosey 系统特权层生成失败"
    fi
fi
set_perm_recursive "$MODPATH" 0 0 0755 0644
for f in "$MODPATH"/*.sh "$MODPATH"/bin/*.sh "$MODPATH/runtime/mosey_server"; do
    set_perm "$f" 0 0 0755
done
CFG=/data/adb/hybrid-mount/config.toml
if [ -f "$CFG" ] && ! grep -q '^\[rules.opairshare_pme110\]' "$CFG"; then
    cp "$CFG" "$BACKUP/hybrid-mount-config.toml" || abort "挂载配置备份失败"
    printf '\n[rules.opairshare_pme110]\ndefault_mode = "magic"\n' >> "$CFG" || abort "挂载配置写入失败"
fi
printf '%s\n' "$BACKUP" > "$STATE/latest-backup"
# The old stack's uninstaller kills every mosey_server, including the new stock
# daemon. Preserve it in the backup and retire that obsolete cleanup hook first.
legacy_uninstall=/data/adb/modules/mosey_stack_pme110/uninstall.sh
if [ -f "$legacy_uninstall" ]; then
    mv "$legacy_uninstall" "$legacy_uninstall.pre-unify" || abort "无法停用旧版全局服务清理脚本"
fi
# Existing mounts and processes remain intact for this boot. KernelSU retires
# only these three replaced modules on the next boot; dependencies stay enabled.
for id in com.fei_ke.unlockcngms mosey_pme110 mosey_stack_pme110; do
    if [ -d "/data/adb/modules/$id" ]; then
        touch "/data/adb/modules/$id/disable" "/data/adb/modules/$id/remove"
    fi
done
# Pre-install the bridge APK and register its two LSPosed scopes during module
# installation so first-time installs only need a single soft reboot.
if [ -d /data/adb/lspd ] && [ -x /system/bin/pm ] && [ -x /system/bin/app_process ] \
    && [ -f "$MODPATH/bin/install-oshare.sh" ] && [ -f "$MODPATH/payload/native/lsposed-setup.jar" ]; then
    sh "$MODPATH/bin/install-oshare.sh" "$MODPATH" install || {
        rc=$?
        ui_print "- OShare 预配置返回 $rc，将在下次启动时自动重试"
    }
fi
ui_print "- 已备份旧模块：$BACKUP"
ui_print "- 合并包已暂存；当前运行会话继续使用已验证配置"
ui_print "- 不会自动重启。临时 root 会随重启失效，先保留本次会话"
