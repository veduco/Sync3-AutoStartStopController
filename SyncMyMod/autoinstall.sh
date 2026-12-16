#!/bin/sh
################################################################################
# Mod Name : Sync 3 Auto Start/Stop Control (Universal Multi-Layout)
# Version  : 2.0
# Target   : Ford / Lincoln Sync 3.4 (8", 10.1" Portrait, 10.1" Landscape, MY20)
# Note     : Users on v1.x must uninstall v1.x prior to installing v2.0.
################################################################################

# ==============================================================================
# 1. USER CONFIGURATION
# ==============================================================================
# ACTION_MODE:
#   "install"       = Fresh v2.0 install or in-place v2.0 re-install ("fix forward")
#   "upgrade"       = Verified in-place v2.0 update only (aborts if v2.0 is not installed)
#   "uninstall"     = Surgical v2.0 block removal across all targets + zero-trace cleanup
#   "force_restore" = Overwrite target QML files from verified v2.0 backups + zero-trace cleanup
ACTION_MODE="install"

# ALLOW_WHILE_DRIVING:
#   1 = Allow opening and changing Auto Start/Stop settings while driving (default)
#   0 = Enforce standard North America driving restrictions
ALLOW_WHILE_DRIVING=1

# TIMING & DEBUG TUNING (Advanced / Optional):
SETTLE_DELAY_MS=1500
PULSE_HOLD_MS=200
VERIFY_RETRY_MS=2000
MAX_RETRIES=3
DEBUG_LOGGING=0

# ==============================================================================
# 2. FMODS ENVIRONMENT & PATHS
# ==============================================================================
PATH=/fs/rwdata/dev:/fs/mp/usr/bin:/fs/mp/bin:/usr/bin:/bin:/sbin:/usr/sbin:$PATH
export PATH

FANCYNAME="Auto Start/Stop Control"
VERSION="2.0"
MODS_TOOLS="MODS_TOOLS"

DISPLAY=/fs/tmpfs/status
USB_MOUNT="/fs/usb0"
FILES_DIR="${USB_MOUNT}/SyncMyMod/files"
USB_BACKUP_DIR="${USB_MOUNT}/SyncMyMod/backups"
USB_LOG="${USB_MOUNT}/SyncMyMod/dass_install.log"

MP_ROOT="/fs/mp"
QML_ROOT="${MP_ROOT}/fordhmi/qml"
IMPORTS_ROOT="${MP_ROOT}/fordhmi/imports"
MOD_STATE_DIR="/fs/rwdata/fmods/mods/dass_eliminator"
BACKUP_DIR="${MOD_STATE_DIR}/backups"
PRE_UPG_DIR="${MOD_STATE_DIR}/pre_upg_tmp"
MANIFEST_FILE="${BACKUP_DIR}/checksums.cksum"
INTERNAL_LOG="${MOD_STATE_DIR}/install.log"
SESSION_LOG="/tmp/dass_session.$$.log"

BLOCK_HELPER="${FILES_DIR}/hmi_block.sh"
SRC_CONTROLLER="${FILES_DIR}/DASSController.qml"
SRC_LOCK_JS="${FILES_DIR}/dass_lock.js"
SRC_MENUPAGE="${FILES_DIR}/DASSMenuPage.qml"
SRC_ROOT_SNIP="${FILES_DIR}/root_loader.qml.in"
SRC_VEH_SWITCH="${FILES_DIR}/vehicle_switch.qml.in"
SRC_VEH_PAGE="${FILES_DIR}/vehicle_page.qml.in"

TARGET_GLOBAL_HOST="${IMPORTS_ROOT}/Hmi/Ford/FullscreenStatusBar.qml"
GLOBAL_HOST_BAK="FullscreenStatusBar.qml.bak"

DASS_QML_DIR="${QML_ROOT}/dass"
TARGET_CONTROLLER="${DASS_QML_DIR}/DASSController.qml"
TARGET_LOCK_JS="${DASS_QML_DIR}/dass_lock.js"
TARGET_MENUPAGE="${DASS_QML_DIR}/DASSMenuPage.qml"
DASS_SETTINGS_DIR="/fs/rwdata/dass"
DASS_SWITCH_JSON="${DASS_SETTINGS_DIR}/switch.json"

LAYOUT_KEYS="base 10inchP 10inchL lincoln-MY20"

BLOCK_NAME="dass-eliminator"
BLOCK_PAGE_NAME="dass-eliminator-page"
BLOCK_IMPORT_LEGACY="dass-eliminator-import"

FS_IS_RW=0

# ==============================================================================
# 3. LAYOUT RESOLUTION, UI, VERIFIED LOGGING & FAIL-CLOSED HELPERS
# ==============================================================================
root_qml_for_key() {
    case "$1" in
        base) echo "${QML_ROOT}/Root.qml" ;;
        *)    echo "${QML_ROOT}/+${1}/Root.qml" ;;
    esac
}

veh_qml_for_key() {
    case "$1" in
        base) echo "${QML_ROOT}/hmisettings/vehicle/VehicleSettings.qml" ;;
        *)    echo "${QML_ROOT}/hmisettings/vehicle/+${1}/VehicleSettings.qml" ;;
    esac
}

veh_bak_for_key() {
    echo "${1}_VehicleSettings.qml.bak"
}

file_has_v2_block() {
    hmi_block_has "$1" "$BLOCK_NAME" ||
    hmi_block_has "$1" "$BLOCK_PAGE_NAME"
}

log_msg() {
    TS="[$(date '+%Y-%m-%d %H:%M:%S')] $1"
    echo "$TS" >> "$SESSION_LOG" 2>/dev/null
    if [ -d "${USB_MOUNT}/SyncMyMod" ]; then
        echo "$TS" >> "$USB_LOG" 2>/dev/null
        sync
    fi
}

output() {
    log_msg "$1"
    echo "${1}" > "$DISPLAY"
    sleep "${2}"
}

progress() {
    echo "PROGRESS ${1}" > "$DISPLAY"
}

flush_log_to_usb_verified() {
    [ -d "${USB_MOUNT}/SyncMyMod" ] || return 1
    sync
    if [ -f "$USB_LOG" ] && [ -s "$USB_LOG" ]; then
        if [ -d "$MOD_STATE_DIR" ]; then
            cp "$USB_LOG" "$INTERNAL_LOG" 2>/dev/null
            sync
        fi
        return 0
    fi
    return 1
}

purge_mod_files() {
    rm -rf "$DASS_QML_DIR" "$DASS_SETTINGS_DIR" 2>/dev/null
}

safe_remount_ro() {
    sync
    if [ "$FS_IS_RW" -eq 1 ]; then
        remount_ro.sh
        FS_IS_RW=0
        sync
    fi
}

safe_remount_rw() {
    remount_rw.sh || abort_install "remount_rw.sh failed to mount /fs/mp read-write."
    FS_IS_RW=1
}

finish_and_reboot() {
    CLEANUP_POLICY="${1:-keep_state}"
    safe_remount_ro
    rm -rf "$PRE_UPG_DIR" 2>/dev/null

    if flush_log_to_usb_verified; then
        if [ "$CLEANUP_POLICY" = "purge_state" ]; then
            rm -rf "$MOD_STATE_DIR" 2>/dev/null
            rmdir /fs/rwdata/fmods/mods 2>/dev/null
            rmdir /fs/rwdata/fmods 2>/dev/null
            sync
        fi
    else
        mkdir -p "$MOD_STATE_DIR" 2>/dev/null
        cat "$SESSION_LOG" >> "$INTERNAL_LOG" 2>/dev/null
        sync
        output "WARN: USB log verify failed; kept log in rwdata." 2
    fi

    rm -f "$SESSION_LOG" 2>/dev/null

    while [ -e "$USB_MOUNT" ]; do
        sleep 1
    done
    output "REBOOT" 3
    exit 0
}

abort_install() {
    REASON="$1"
    WAS_RW="$FS_IS_RW"
    safe_remount_ro
    rm -rf "$PRE_UPG_DIR" 2>/dev/null
    output "ABORTED: ${REASON}" 5

    if ! flush_log_to_usb_verified; then
        mkdir -p "$MOD_STATE_DIR" 2>/dev/null
        cat "$SESSION_LOG" >> "$INTERNAL_LOG" 2>/dev/null
        sync
    fi
    rm -f "$SESSION_LOG" 2>/dev/null

    if [ "$WAS_RW" -eq 0 ]; then
        output "No system files were modified. Remove USB stick to exit." 2
        while [ -e "$USB_MOUNT" ]; do
            sleep 1
        done
        slay instutility 2>/dev/null || output "REBOOT" 2
        exit 1
    else
        output "Rollback completed. Remove USB stick to reboot." 2
        while [ -e "$USB_MOUNT" ]; do
            sleep 1
        done
        output "REBOOT" 3
        exit 1
    fi
}

trap 'abort_install "Interrupted by signal."' INT TERM HUP

# ==============================================================================
# 4. LAUNCH FMODS INSTALLER UI & PREFLIGHT CHECKS (READ-ONLY)
# ==============================================================================
: > "$SESSION_LOG"
echo "------------------------------------------------------------" >> "$USB_LOG" 2>/dev/null
log_msg "=== Session start: ${FANCYNAME} v${VERSION} (MODE=${ACTION_MODE}) ==="

if [ -x /fs/rwdata/dev/instutility ]; then
    cp /fs/rwdata/dev/instutility /tmp/instutility
    chmod +x /tmp/instutility
    /tmp/instutility &
    sleep 3
fi

output "DEV ${FANCYNAME} v${VERSION} (${ACTION_MODE})" 2
progress 5
output "Running preflight checks..." 1

if [ ! -f /fs/rwdata/dev/mods_tools.txt ] || ! grep -q "${MODS_TOOLS}" /fs/rwdata/dev/mods_tools.txt; then
    abort_install "FMods Tools not detected. Install FMods Tools first."
fi

for cmd in awk sed grep cmp cksum cp rm mkdir mv chmod sync cat remount_rw.sh remount_ro.sh; do
    command -v "$cmd" >/dev/null 2>&1 || abort_install "Missing required binary: ${cmd}"
done

[ -f "$BLOCK_HELPER" ] && [ -r "$BLOCK_HELPER" ] || abort_install "Missing helper on USB: ${BLOCK_HELPER}"
. "$BLOCK_HELPER"

[ -f "$TARGET_GLOBAL_HOST" ] && [ ! -L "$TARGET_GLOBAL_HOST" ] && [ -r "$TARGET_GLOBAL_HOST" ] && [ -s "$TARGET_GLOBAL_HOST" ] \
    || abort_install "Global host QML missing, symlinked, or unreadable: ${TARGET_GLOBAL_HOST}"

ACTIVE_KEYS=""
ALL_TARGETS="$TARGET_GLOBAL_HOST"
ALL_BAK_NAMES="$GLOBAL_HOST_BAK"
for key in $LAYOUT_KEYS; do
    vq="$(veh_qml_for_key "$key")"
    if [ -f "$vq" ] && [ ! -L "$vq" ]; then
        [ -r "$vq" ] && [ -s "$vq" ] || abort_install "Target QML unreadable or empty: ${vq}"
        ACTIVE_KEYS="${ACTIVE_KEYS} ${key}"
        ALL_TARGETS="${ALL_TARGETS} ${vq}"
        ALL_BAK_NAMES="${ALL_BAK_NAMES} $(veh_bak_for_key "$key")"
    fi
done
ACTIVE_KEYS="${ACTIVE_KEYS# }"

[ -n "$ACTIVE_KEYS" ] || abort_install "No compatible Sync 3 VehicleSettings.qml layouts found!"

if [ -d "$MOD_STATE_DIR" ]; then
    log_msg "Internal state dir present at startup: ${MOD_STATE_DIR}"
else
    log_msg "Internal state dir clean (not present) at startup."
fi
log_msg "Global host: ${TARGET_GLOBAL_HOST}"
log_msg "Detected VehicleSettings layouts: ${ACTIVE_KEYS}"

# ==============================================================================
# 5. EXECUTE ACTION_MODE
# ==============================================================================
case "$ACTION_MODE" in
    install|upgrade)
        progress 15
        for src in "$SRC_CONTROLLER" "$SRC_LOCK_JS" "$SRC_MENUPAGE" "$SRC_ROOT_SNIP" "$SRC_VEH_SWITCH" "$SRC_VEH_PAGE"; do
            [ -f "$src" ] && [ -r "$src" ] && [ -s "$src" ] \
                || abort_install "Missing USB file: ${src}"
        done

        # Fail-closed guard: block direct install over legacy v1.x (must uninstall v1.x first)
        for key in $LAYOUT_KEYS; do
            rq="$(root_qml_for_key "$key")"
            if [ -f "$rq" ] && [ ! -L "$rq" ] && hmi_block_has "$rq" "$BLOCK_NAME"; then
                abort_install "Legacy v1.x block found in ${rq}. Uninstall v1.x before installing v2.0."
            fi
            vq="$(veh_qml_for_key "$key")"
            if [ -f "$vq" ] && [ ! -L "$vq" ] && hmi_block_has "$vq" "$BLOCK_IMPORT_LEGACY"; then
                abort_install "Legacy v1.0 block found in ${vq}. Uninstall v1.0 before installing v2.0."
            fi
        done
        if [ -f "${BACKUP_DIR}/Root.qml.bak" ] || [ -f "${BACKUP_DIR}/10inchP_Root.qml.bak" ]; then
            abort_install "Legacy v1.x backups detected in rwdata. Uninstall v1.x before installing v2.0."
        fi
        if [ -f "${MOD_STATE_DIR}/installed.txt" ] && grep -q "^DASS_CONTROL_1\." "${MOD_STATE_DIR}/installed.txt" 2>/dev/null; then
            abort_install "Legacy v1.x state detected. Uninstall v1.x before installing v2.0."
        fi

        IS_UPGRADE=0
        if [ -f "${MOD_STATE_DIR}/installed.txt" ] || hmi_block_has "$TARGET_GLOBAL_HOST" "$BLOCK_NAME"; then
            IS_UPGRADE=1
        fi

        if [ "$ACTION_MODE" = "upgrade" ] && [ "$IS_UPGRADE" -eq 0 ]; then
            abort_install "v2.0 is not currently installed! Use ACTION_MODE=install."
        fi

        if [ "$IS_UPGRADE" -eq 0 ]; then
            for tf in $ALL_TARGETS; do
                if file_has_v2_block "$tf"; then
                    abort_install "Existing mod blocks found without v2.0 install state (${tf}). Uninstall first."
                fi
            done
            if [ -d "$BACKUP_DIR" ]; then
                log_msg "Clearing orphaned internal backup directory from prior incomplete run..."
                rm -rf "$BACKUP_DIR"
            fi
        fi

        for num_val in "$SETTLE_DELAY_MS" "$PULSE_HOLD_MS" "$VERIFY_RETRY_MS" "$MAX_RETRIES"; do
            case "$num_val" in
                ''|*[!0-9]*) abort_install "Invalid non-numeric timing parameter: ${num_val}" ;;
            esac
        done
        [ "$PULSE_HOLD_MS" -ge 50 ] || abort_install "PULSE_HOLD_MS must be >= 50ms."
        [ "$SETTLE_DELAY_MS" -ge 100 ] || abort_install "SETTLE_DELAY_MS must be >= 100ms."
        [ "$VERIFY_RETRY_MS" -ge 250 ] || abort_install "VERIFY_RETRY_MS must be >= 250ms."

        BoolDriving="true"
        [ "$ALLOW_WHILE_DRIVING" = "0" ] && BoolDriving="false"
        BoolDebug="false"
        [ "$DEBUG_LOGGING" = "1" ] && BoolDebug="true"

        # Stage templated files inside rwdata state dir to avoid /tmp inode/RAM exhaustion
        mkdir -p "$MOD_STATE_DIR" || abort_install "Could not create internal state directory in rwdata."
        STAGE_CTRL="${MOD_STATE_DIR}/stage_DASSController.qml"
        STAGE_MENU="${MOD_STATE_DIR}/stage_DASSMenuPage.qml"
        STAGE_SWITCH="${MOD_STATE_DIR}/stage_vehicle_switch.qml.in"

        sed -e "s/readonly property int settleDelayMs: .*/readonly property int settleDelayMs: ${SETTLE_DELAY_MS}/" \
            -e "s/readonly property int pulseHoldMs: .*/readonly property int pulseHoldMs: ${PULSE_HOLD_MS}/" \
            -e "s/readonly property int verifyRetryMs: .*/readonly property int verifyRetryMs: ${VERIFY_RETRY_MS}/" \
            -e "s/readonly property int maxRetries: .*/readonly property int maxRetries: ${MAX_RETRIES}/" \
            -e "s/readonly property bool debugLogging: .*/readonly property bool debugLogging: ${BoolDebug}/" \
            "$SRC_CONTROLLER" > "$STAGE_CTRL" || abort_install "Failed staging DASSController.qml."

        sed -e "s/readonly property bool allowWhileDriving: .*/readonly property bool allowWhileDriving: ${BoolDriving}/" \
            -e "s/readonly property int pulseHoldMs: .*/readonly property int pulseHoldMs: ${PULSE_HOLD_MS}/" \
            -e "s/readonly property bool debugLogging: .*/readonly property bool debugLogging: ${BoolDebug}/" \
            "$SRC_MENUPAGE" > "$STAGE_MENU" || {
                rm -f "$STAGE_CTRL"
                abort_install "Failed staging DASSMenuPage.qml."
            }

        sed -e "s/readonly property bool allowWhileDriving: .*/readonly property bool allowWhileDriving: ${BoolDriving}/" \
            "$SRC_VEH_SWITCH" > "$STAGE_SWITCH" || {
                rm -f "$STAGE_CTRL" "$STAGE_MENU"
                abort_install "Failed staging vehicle_switch.qml.in."
            }

        [ -s "$STAGE_CTRL" ] && [ -s "$STAGE_MENU" ] && [ -s "$STAGE_SWITCH" ] || {
            rm -f "$STAGE_CTRL" "$STAGE_MENU" "$STAGE_SWITCH"
            abort_install "Staged QML file is empty."
        }

        progress 25
        output "Testing QML block injection (dry-run)..." 1
        DRY_OK=1

        DRY_HOST="${MOD_STATE_DIR}/dry_Host.qml"
        BASE_HOST="${MOD_STATE_DIR}/base_Host.qml"
        if cp "$TARGET_GLOBAL_HOST" "$DRY_HOST" && cp "$TARGET_GLOBAL_HOST" "$BASE_HOST"; then
            hmi_block_out "$BASE_HOST" "$BLOCK_NAME" || DRY_OK=0
            [ "$DRY_OK" -eq 1 ] && { hmi_block_in "$DRY_HOST" "$SRC_ROOT_SNIP" "$BLOCK_NAME" || DRY_OK=0; }
            [ "$DRY_OK" -eq 1 ] && { hmi_block_out "$DRY_HOST" "$BLOCK_NAME" || DRY_OK=0; }
            [ "$DRY_OK" -eq 1 ] && { cmp -s "$BASE_HOST" "$DRY_HOST" || DRY_OK=0; }
        else
            DRY_OK=0
        fi
        rm -f "$DRY_HOST" "$BASE_HOST"

        if [ "$DRY_OK" -eq 1 ]; then
            for key in $ACTIVE_KEYS; do
                vq="$(veh_qml_for_key "$key")"
                DRY_VEH="${MOD_STATE_DIR}/dry_${key}_Veh.qml"
                BASE_VEH="${MOD_STATE_DIR}/base_${key}_Veh.qml"
                if ! cp "$vq" "$DRY_VEH" || ! cp "$vq" "$BASE_VEH"; then
                    rm -f "$DRY_VEH" "$BASE_VEH"
                    DRY_OK=0
                    break
                fi

                hmi_block_out "$BASE_VEH" "$BLOCK_NAME" || DRY_OK=0
                hmi_block_out "$BASE_VEH" "$BLOCK_PAGE_NAME" || DRY_OK=0

                if [ "$DRY_OK" -eq 1 ]; then
                    hmi_block_in "$DRY_VEH" "$STAGE_SWITCH" "$BLOCK_NAME" "after:scrollableAreaContent: [" || DRY_OK=0
                    hmi_block_in "$DRY_VEH" "$SRC_VEH_PAGE" "$BLOCK_PAGE_NAME" || DRY_OK=0
                fi

                if [ "$DRY_OK" -eq 1 ]; then
                    hmi_block_out "$DRY_VEH" "$BLOCK_NAME" || DRY_OK=0
                    hmi_block_out "$DRY_VEH" "$BLOCK_PAGE_NAME" || DRY_OK=0
                    cmp -s "$BASE_VEH" "$DRY_VEH" || DRY_OK=0
                fi

                rm -f "$DRY_VEH" "$BASE_VEH"
                if [ "$DRY_OK" -ne 1 ]; then
                    log_msg "Dry-run failed on VehicleSettings variant: ${key}"
                    break
                fi
            done
        fi

        if [ "$DRY_OK" -ne 1 ]; then
            rm -f "$STAGE_CTRL" "$STAGE_MENU" "$STAGE_SWITCH"
            abort_install "Dry-run QML injection/roundtrip check failed."
        fi

        progress 45
        mkdir -p "$BACKUP_DIR" "$USB_BACKUP_DIR" || {
            rm -f "$STAGE_CTRL" "$STAGE_MENU" "$STAGE_SWITCH"
            abort_install "Could not create backup directories."
        }

        if [ "$IS_UPGRADE" -eq 1 ]; then
            output "Existing v2.0 install detected; verifying stock backups..." 1

            if [ ! -s "$MANIFEST_FILE" ] && [ -s "${USB_BACKUP_DIR}/checksums.cksum" ]; then
                log_msg "Restoring internal backup directory from USB SyncMyMod/backups/..."
                for bak_name in $ALL_BAK_NAMES; do
                    [ -f "${USB_BACKUP_DIR}/${bak_name}" ] && cp -p "${USB_BACKUP_DIR}/${bak_name}" "${BACKUP_DIR}/${bak_name}" 2>/dev/null
                done
                cp "${USB_BACKUP_DIR}/checksums.cksum" "$MANIFEST_FILE" 2>/dev/null
            fi

            [ -s "$MANIFEST_FILE" ] || {
                rm -f "$STAGE_CTRL" "$STAGE_MENU" "$STAGE_SWITCH"
                abort_install "Existing v2.0 install found, but checksums.cksum is missing!"
            }

            for bak_name in $ALL_BAK_NAMES; do
                if [ ! -f "${BACKUP_DIR}/${bak_name}" ] && [ -f "${USB_BACKUP_DIR}/${bak_name}" ]; then
                    cp -p "${USB_BACKUP_DIR}/${bak_name}" "${BACKUP_DIR}/${bak_name}" 2>/dev/null
                fi
                [ -f "${BACKUP_DIR}/${bak_name}" ] || {
                    rm -f "$STAGE_CTRL" "$STAGE_MENU" "$STAGE_SWITCH"
                    abort_install "Missing expected v2.0 stock backup: ${bak_name}"
                }
                if file_has_v2_block "${BACKUP_DIR}/${bak_name}"; then
                    rm -f "$STAGE_CTRL" "$STAGE_MENU" "$STAGE_SWITCH"
                    abort_install "Backup ${bak_name} contains mod markers! Refusing update."
                fi
            done

            CURRENT_CKSUM="$(cd "$BACKUP_DIR" && cksum $ALL_BAK_NAMES)"
            SAVED_CKSUM="$(cat "$MANIFEST_FILE")"
            if [ "$CURRENT_CKSUM" != "$SAVED_CKSUM" ]; then
                rm -f "$STAGE_CTRL" "$STAGE_MENU" "$STAGE_SWITCH"
                abort_install "Existing v2.0 stock backup checksum mismatch! Refusing update."
            fi
        else
            output "Creating verified v2.0 backups in rwdata and USB..." 1
            rm -f "${USB_BACKUP_DIR}"/*.bak "${USB_BACKUP_DIR}/checksums.cksum" 2>/dev/null

            if ! cp -p "$TARGET_GLOBAL_HOST" "${BACKUP_DIR}/${GLOBAL_HOST_BAK}" ||
               ! cmp -s "$TARGET_GLOBAL_HOST" "${BACKUP_DIR}/${GLOBAL_HOST_BAK}"; then
                rm -rf "$BACKUP_DIR"
                rm -f "$STAGE_CTRL" "$STAGE_MENU" "$STAGE_SWITCH"
                abort_install "Failed creating stock backup for FullscreenStatusBar.qml."
            fi

            for key in $ACTIVE_KEYS; do
                vq="$(veh_qml_for_key "$key")"
                vb="${BACKUP_DIR}/$(veh_bak_for_key "$key")"
                if ! cp -p "$vq" "$vb" || ! cmp -s "$vq" "$vb"; then
                    rm -rf "$BACKUP_DIR"
                    rm -f "$STAGE_CTRL" "$STAGE_MENU" "$STAGE_SWITCH"
                    abort_install "Failed creating/verifying internal backup for layout ${key}."
                fi
            done

            if ! (cd "$BACKUP_DIR" && cksum $ALL_BAK_NAMES > "$MANIFEST_FILE") || [ ! -s "$MANIFEST_FILE" ]; then
                rm -rf "$BACKUP_DIR"
                rm -f "$STAGE_CTRL" "$STAGE_MENU" "$STAGE_SWITCH"
                abort_install "Failed generating backup checksum manifest."
            fi
        fi

        USB_SYNC_OK=1
        for bak_name in $ALL_BAK_NAMES; do
            cp "${BACKUP_DIR}/${bak_name}" "${USB_BACKUP_DIR}/${bak_name}" || USB_SYNC_OK=0
        done
        cp "$MANIFEST_FILE" "${USB_BACKUP_DIR}/checksums.cksum" || USB_SYNC_OK=0
        sync
        for bak_name in $ALL_BAK_NAMES; do
            cmp -s "${BACKUP_DIR}/${bak_name}" "${USB_BACKUP_DIR}/${bak_name}" || USB_SYNC_OK=0
        done
        cmp -s "$MANIFEST_FILE" "${USB_BACKUP_DIR}/checksums.cksum" || USB_SYNC_OK=0

        if [ "$USB_SYNC_OK" -ne 1 ]; then
            [ "$IS_UPGRADE" -eq 0 ] && rm -rf "$BACKUP_DIR"
            rm -f "$STAGE_CTRL" "$STAGE_MENU" "$STAGE_SWITCH"
            abort_install "Mandatory USB backup verification failed! Check USB free space."
        fi
        log_msg "Verified internal and USB stock backups (${ALL_BAK_NAMES})."

        PRE_CKSUM_LOG="${MOD_STATE_DIR}/pre_cksum.txt"
        : > "$PRE_CKSUM_LOG"
        for sf in $ALL_TARGETS; do
            echo "$(cksum "$sf")  $sf" >> "$PRE_CKSUM_LOG"
        done

        progress 65
        output "Mounting filesystem RW..." 1
        safe_remount_rw

        SHADOW_MISMATCH=0
        for sf in $ALL_TARGETS; do
            pre_line="$(grep -F "  $sf" "$PRE_CKSUM_LOG" | head -n 1)"
            post_line="$(cksum "$sf")  $sf"
            if [ "$pre_line" != "$post_line" ]; then
                SHADOW_MISMATCH=1
                log_msg "Shadow mismatch on $sf: pre=[$pre_line] post=[$post_line]"
            fi
        done
        rm -f "$PRE_CKSUM_LOG"

        if [ "$SHADOW_MISMATCH" -ne 0 ]; then
            [ "$IS_UPGRADE" -eq 0 ] && rm -rf "$BACKUP_DIR"
            rm -f "$STAGE_CTRL" "$STAGE_MENU" "$STAGE_SWITCH"
            abort_install "Overlay image shadow mismatch detected on target QML files."
        fi

        if [ "$IS_UPGRADE" -eq 1 ]; then
            rm -rf "$PRE_UPG_DIR" 2>/dev/null
            mkdir -p "$PRE_UPG_DIR" || {
                rm -f "$STAGE_CTRL" "$STAGE_MENU" "$STAGE_SWITCH"
                abort_install "Failed creating rwdata rollback directory."
            }
            cp -p "$TARGET_GLOBAL_HOST" "${PRE_UPG_DIR}/${GLOBAL_HOST_BAK}" || {
                rm -rf "$PRE_UPG_DIR"
                rm -f "$STAGE_CTRL" "$STAGE_MENU" "$STAGE_SWITCH"
                abort_install "Failed snapshotting FullscreenStatusBar.qml before update."
            }
            for key in $ACTIVE_KEYS; do
                cp -p "$(veh_qml_for_key "$key")" "${PRE_UPG_DIR}/$(veh_bak_for_key "$key")" || {
                    rm -rf "$PRE_UPG_DIR"
                    rm -f "$STAGE_CTRL" "$STAGE_MENU" "$STAGE_SWITCH"
                    abort_install "Failed snapshotting live VehicleSettings.qml before update."
                }
            done
            [ -f "$TARGET_CONTROLLER" ] && cp -p "$TARGET_CONTROLLER" "${PRE_UPG_DIR}/DASSController.qml" 2>/dev/null
            [ -f "$TARGET_LOCK_JS" ] && cp -p "$TARGET_LOCK_JS" "${PRE_UPG_DIR}/dass_lock.js" 2>/dev/null
            [ -f "$TARGET_MENUPAGE" ] && cp -p "$TARGET_MENUPAGE" "${PRE_UPG_DIR}/DASSMenuPage.qml" 2>/dev/null
        fi

        progress 80
        if [ "$IS_UPGRADE" -eq 1 ]; then
            output "Updating Auto Start/Stop v${VERSION} across all layouts..." 1
        else
            output "Installing Auto Start/Stop v${VERSION} across all layouts..." 1
        fi

        APPLY_OK=1
        if ! mkdir -p "$DASS_QML_DIR" "$DASS_SETTINGS_DIR" ||
           ! cp "$STAGE_CTRL" "$TARGET_CONTROLLER" ||
           ! cp "$SRC_LOCK_JS" "$TARGET_LOCK_JS" ||
           ! cp "$STAGE_MENU" "$TARGET_MENUPAGE" ||
           ! chmod 644 "$TARGET_CONTROLLER" "$TARGET_LOCK_JS" "$TARGET_MENUPAGE"; then
            APPLY_OK=0
        fi

        if [ "$APPLY_OK" -eq 1 ]; then
            hmi_block_in "$TARGET_GLOBAL_HOST" "$SRC_ROOT_SNIP" "$BLOCK_NAME" &&
            [ -s "$TARGET_GLOBAL_HOST" ] || {
                APPLY_OK=0
                log_msg "Failed applying loader block to ${TARGET_GLOBAL_HOST}"
            }
        fi

        if [ "$APPLY_OK" -eq 1 ]; then
            for key in $ACTIVE_KEYS; do
                vq="$(veh_qml_for_key "$key")"
                hmi_block_in "$vq" "$STAGE_SWITCH" "$BLOCK_NAME" "after:scrollableAreaContent: [" &&
                hmi_block_in "$vq" "$SRC_VEH_PAGE" "$BLOCK_PAGE_NAME" &&
                [ -s "$vq" ] || {
                    APPLY_OK=0
                    log_msg "Failed applying QML blocks on layout: ${key}"
                    break
                }
            done
        fi

        if [ "$APPLY_OK" -ne 1 ]; then
            if [ "$IS_UPGRADE" -eq 1 ]; then
                log_msg "Update failed mid-flight; restoring previous working state..."
                [ -f "${PRE_UPG_DIR}/${GLOBAL_HOST_BAK}" ] && cp -p "${PRE_UPG_DIR}/${GLOBAL_HOST_BAK}" "$TARGET_GLOBAL_HOST" 2>/dev/null
                for key in $ACTIVE_KEYS; do
                    [ -f "${PRE_UPG_DIR}/$(veh_bak_for_key "$key")" ] && cp -p "${PRE_UPG_DIR}/$(veh_bak_for_key "$key")" "$(veh_qml_for_key "$key")" 2>/dev/null
                done
                [ -f "${PRE_UPG_DIR}/DASSController.qml" ] && cp -p "${PRE_UPG_DIR}/DASSController.qml" "$TARGET_CONTROLLER" 2>/dev/null
                [ -f "${PRE_UPG_DIR}/dass_lock.js" ] && cp -p "${PRE_UPG_DIR}/dass_lock.js" "$TARGET_LOCK_JS" 2>/dev/null
                [ -f "${PRE_UPG_DIR}/DASSMenuPage.qml" ] && cp -p "${PRE_UPG_DIR}/DASSMenuPage.qml" "$TARGET_MENUPAGE" 2>/dev/null
                rm -rf "$PRE_UPG_DIR" "$STAGE_CTRL" "$STAGE_MENU" "$STAGE_SWITCH" 2>/dev/null
                abort_install "Update failed; restored previous working installation."
            else
                log_msg "Install failed mid-flight; restoring verified stock backups..."
                cp -p "${BACKUP_DIR}/${GLOBAL_HOST_BAK}" "$TARGET_GLOBAL_HOST" 2>/dev/null
                for key in $ACTIVE_KEYS; do
                    cp -p "${BACKUP_DIR}/$(veh_bak_for_key "$key")" "$(veh_qml_for_key "$key")" 2>/dev/null
                done
                purge_mod_files
                rm -rf "$BACKUP_DIR" "$STAGE_CTRL" "$STAGE_MENU" "$STAGE_SWITCH" 2>/dev/null
                abort_install "QML block apply failed; restored originals."
            fi
        fi

        if [ ! -f "$DASS_SWITCH_JSON" ] || ! grep -q '"mode"' "$DASS_SWITCH_JSON" 2>/dev/null; then
            printf '{"mode":0,"lastEnabled":true}                    \n' > "$DASS_SWITCH_JSON"
            log_msg "Initialized default switch.json -> mode 0 (Enabled after startup)."
        fi
        chmod 666 "$DASS_SWITCH_JSON" 2>/dev/null

        rm -rf "$PRE_UPG_DIR" "$STAGE_CTRL" "$STAGE_MENU" "$STAGE_SWITCH" 2>/dev/null
        echo "DASS_CONTROL_${VERSION}" > "${MOD_STATE_DIR}/installed.txt"

        progress 92
        output "Setting RO permissions & checking overlay visibility..." 1
        safe_remount_ro

        VERIFY_RO_OK=1
        [ -f "$TARGET_CONTROLLER" ] && [ -f "$TARGET_LOCK_JS" ] && [ -f "$TARGET_MENUPAGE" ] || VERIFY_RO_OK=0
        hmi_block_has "$TARGET_GLOBAL_HOST" "$BLOCK_NAME" || VERIFY_RO_OK=0
        for key in $ACTIVE_KEYS; do
            vq="$(veh_qml_for_key "$key")"
            hmi_block_has "$vq" "$BLOCK_NAME" &&
            hmi_block_has "$vq" "$BLOCK_PAGE_NAME" || VERIFY_RO_OK=0
        done

        if [ "$VERIFY_RO_OK" -ne 1 ]; then
            if [ "$IS_UPGRADE" -eq 0 ]; then
                safe_remount_rw
                cp -p "${BACKUP_DIR}/${GLOBAL_HOST_BAK}" "$TARGET_GLOBAL_HOST" 2>/dev/null
                for key in $ACTIVE_KEYS; do
                    cp -p "${BACKUP_DIR}/$(veh_bak_for_key "$key")" "$(veh_qml_for_key "$key")" 2>/dev/null
                done
                purge_mod_files
                rm -rf "$BACKUP_DIR" "${MOD_STATE_DIR}/installed.txt" 2>/dev/null
            fi
            abort_install "An update overlay image is hiding /fs/mp changes."
        fi

        progress 100
        if [ "$IS_UPGRADE" -eq 1 ]; then
            output "${FANCYNAME} updated to v${VERSION}! Remove USB stick to reboot." 1
        else
            output "${FANCYNAME} v${VERSION} installed! Remove USB stick to reboot." 1
        fi
        finish_and_reboot "keep_state"
        ;;

    uninstall)
        progress 25
        output "Testing surgical block removal (dry-run)..." 1
        mkdir -p "$MOD_STATE_DIR" 2>/dev/null

        DRY_HOST="${MOD_STATE_DIR}/uninst_Host.qml"
        cp "$TARGET_GLOBAL_HOST" "$DRY_HOST" && hmi_block_out "$DRY_HOST" "$BLOCK_NAME" || {
            rm -f "$DRY_HOST"
            abort_install "Surgical dry-run failed on FullscreenStatusBar.qml. Use ACTION_MODE=force_restore."
        }
        rm -f "$DRY_HOST"

        for key in $ACTIVE_KEYS; do
            vq="$(veh_qml_for_key "$key")"
            DRY_VEH="${MOD_STATE_DIR}/uninst_${key}_Veh.qml"
            cp "$vq" "$DRY_VEH" || {
                rm -f "$DRY_VEH"
                abort_install "Failed staging VehicleSettings.qml (${key})."
            }
            if ! hmi_block_out "$DRY_VEH" "$BLOCK_NAME" ||
               ! hmi_block_out "$DRY_VEH" "$BLOCK_PAGE_NAME"; then
                rm -f "$DRY_VEH"
                abort_install "Surgical dry-run failed on ${key}. Use ACTION_MODE=force_restore instead."
            fi
            rm -f "$DRY_VEH"
        done

        progress 60
        output "Mounting filesystem RW..." 1
        safe_remount_rw

        progress 75
        output "Removing Auto Start/Stop v${VERSION} blocks & purging mod files..." 1
        hmi_block_out "$TARGET_GLOBAL_HOST" "$BLOCK_NAME" \
            || abort_install "Surgical block removal failed on FullscreenStatusBar.qml."

        for key in $ACTIVE_KEYS; do
            vq="$(veh_qml_for_key "$key")"
            hmi_block_out "$vq" "$BLOCK_NAME" &&
            hmi_block_out "$vq" "$BLOCK_PAGE_NAME" \
                || abort_install "Surgical block removal failed on ${key}. Run ACTION_MODE=force_restore."
        done

        purge_mod_files

        progress 90
        output "Setting RO permissions..." 1
        safe_remount_ro

        progress 100
        output "Surgical uninstall complete! Remove USB stick to reboot." 1
        finish_and_reboot "purge_state"
        ;;

    force_restore)
        progress 25
        output "Verifying v2.0 backup files and checksums..." 1

        SRC_BK_DIR=""
        if [ -s "$MANIFEST_FILE" ]; then
            SRC_BK_DIR="$BACKUP_DIR"
        elif [ -s "${USB_BACKUP_DIR}/checksums.cksum" ]; then
            SRC_BK_DIR="$USB_BACKUP_DIR"
            log_msg "Using verified backups from USB SyncMyMod/backups/."
        else
            abort_install "No checksums.cksum found in rwdata or USB!"
        fi

        for bak_name in $ALL_BAK_NAMES; do
            [ -f "${SRC_BK_DIR}/${bak_name}" ] || abort_install "Missing v2.0 backup file in ${SRC_BK_DIR}: ${bak_name}"
        done

        CURRENT_CKSUM="$(cd "$SRC_BK_DIR" && cksum $ALL_BAK_NAMES)"
        SAVED_CKSUM="$(cat "${SRC_BK_DIR}/checksums.cksum")"
        [ "$CURRENT_CKSUM" = "$SAVED_CKSUM" ] \
            || abort_install "Backup checksum mismatch in ${SRC_BK_DIR}! Refusing to overwrite."

        progress 60
        output "Mounting filesystem RW..." 1
        safe_remount_rw

        progress 75
        output "Restoring original QML files & purging all mod traces..." 1

        cp -p "${SRC_BK_DIR}/${GLOBAL_HOST_BAK}" "${TARGET_GLOBAL_HOST}.restore_tmp" &&
        mv -f "${TARGET_GLOBAL_HOST}.restore_tmp" "$TARGET_GLOBAL_HOST" &&
        cmp -s "${SRC_BK_DIR}/${GLOBAL_HOST_BAK}" "$TARGET_GLOBAL_HOST" \
            || abort_install "Failed restoring FullscreenStatusBar.qml from backup."

        for key in $ACTIVE_KEYS; do
            vq="$(veh_qml_for_key "$key")"
            vb="${SRC_BK_DIR}/$(veh_bak_for_key "$key")"
            cp -p "$vb" "${vq}.restore_tmp" && mv -f "${vq}.restore_tmp" "$vq" &&
            cmp -s "$vb" "$vq" || abort_install "Failed restoring ${vq} from backup."
        done

        purge_mod_files

        progress 90
        output "Setting RO permissions..." 1
        safe_remount_ro

        progress 100
        output "Full backup restore complete! Remove USB stick to reboot." 1
        finish_and_reboot "purge_state"
        ;;

    *)
        abort_install "Invalid ACTION_MODE: ${ACTION_MODE}"
        ;;
esac
