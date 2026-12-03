#!/bin/sh
################################################################################
# Mod Name : Sync 3 Auto Start/Stop Control (+10inchP)
# Target   : Ford Sync 3.4 (10.1" Portrait) with FMods Tools
################################################################################

# ==============================================================================
# 1. USER CONFIGURATION
# ==============================================================================
# ACTION_MODE:
#   "install"       = Fresh install, or verified in-place update if already installed
#   "upgrade"       = Verified in-place update only (aborts if not already installed)
#   "uninstall"     = Surgical block removal (preserves other mods) + zero-trace cleanup
#   "force_restore" = Overwrite QML files from verified backups + zero-trace cleanup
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
VERSION="1.1"
MODS_TOOLS="MODS_TOOLS"

DISPLAY=/fs/tmpfs/status
USB_MOUNT="/fs/usb0"
FILES_DIR="${USB_MOUNT}/SyncMyMod/files"
USB_BACKUP_DIR="${USB_MOUNT}/SyncMyMod/backups"
USB_LOG="${USB_MOUNT}/SyncMyMod/dass_install.log"

MP_ROOT="/fs/mp"
MOD_STATE_DIR="/fs/rwdata/fmods/mods/dass_eliminator"
BACKUP_DIR="${MOD_STATE_DIR}/backups"
MANIFEST_FILE="${BACKUP_DIR}/checksums.cksum"
INTERNAL_LOG="${MOD_STATE_DIR}/install.log"
SESSION_LOG="/tmp/dass_session.$$.log"

BLOCK_HELPER="${FILES_DIR}/hmi_block.sh"
SRC_CONTROLLER="${FILES_DIR}/DASSController.qml"
SRC_MENUPAGE="${FILES_DIR}/DASSMenuPage.qml"
SRC_ROOT_SNIP="${FILES_DIR}/root_loader.qml.in"
SRC_VEH_SWITCH="${FILES_DIR}/vehicle_switch.qml.in"
SRC_VEH_PAGE="${FILES_DIR}/vehicle_page.qml.in"

TARGET_ROOT_QML="${MP_ROOT}/fordhmi/qml/+10inchP/Root.qml"
TARGET_VEH_QML="${MP_ROOT}/fordhmi/qml/hmisettings/vehicle/+10inchP/VehicleSettings.qml"
DASS_QML_DIR="${MP_ROOT}/fordhmi/qml/dass"
TARGET_CONTROLLER="${DASS_QML_DIR}/DASSController.qml"
TARGET_MENUPAGE="${DASS_QML_DIR}/DASSMenuPage.qml"
DASS_SETTINGS_DIR="/fs/rwdata/dass"
DASS_SWITCH_JSON="${DASS_SETTINGS_DIR}/switch.json"

# Legacy paths from earlier versions (cleaned on uninstall/force_restore)
LEGACY_PLUS_CTRL="${MP_ROOT}/fordhmi/qml/+10inchP/DASSController.qml"
LEGACY_IMPORT_DIR="${MP_ROOT}/fordhmi/imports/DASSMod"

BLOCK_NAME="dass-eliminator"
BLOCK_PAGE_NAME="dass-eliminator-page"
BLOCK_IMPORT_LEGACY="dass-eliminator-import"

FS_IS_RW=0

# ==============================================================================
# 3. UI, VERIFIED LOGGING & FAIL-CLOSED HELPERS
# ==============================================================================
log_msg() {
    TS="[$(date '+%Y-%m-%d %H:%M:%S')] $1"
    echo "$TS" >> "$SESSION_LOG" 2>/dev/null
    if [ -d "$MOD_STATE_DIR" ]; then
        echo "$TS" >> "$INTERNAL_LOG" 2>/dev/null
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
    if [ ! -d "${USB_MOUNT}/SyncMyMod" ]; then
        return 1
    fi

    COMBINED_TMP="/tmp/dass_usb_combined.$$.log"
    : > "$COMBINED_TMP" || return 1

    if [ -f "$USB_LOG" ] && [ -s "$USB_LOG" ]; then
        cat "$USB_LOG" >> "$COMBINED_TMP" 2>/dev/null || return 1
        echo "------------------------------------------------------------" >> "$COMBINED_TMP"
    elif [ -f "$INTERNAL_LOG" ] && [ -s "$INTERNAL_LOG" ]; then
        cat "$INTERNAL_LOG" >> "$COMBINED_TMP" 2>/dev/null || return 1
        echo "------------------------------------------------------------" >> "$COMBINED_TMP"
    fi

    if [ -f "$SESSION_LOG" ] && [ -s "$SESSION_LOG" ]; then
        cat "$SESSION_LOG" >> "$COMBINED_TMP" 2>/dev/null || return 1
    fi

    [ -s "$COMBINED_TMP" ] || {
        rm -f "$COMBINED_TMP"
        return 1
    }

    cp "$COMBINED_TMP" "$USB_LOG" 2>/dev/null || {
        rm -f "$COMBINED_TMP"
        return 1
    }
    sync

    if [ -f "$USB_LOG" ] && [ -s "$USB_LOG" ] && cmp -s "$COMBINED_TMP" "$USB_LOG"; then
        rm -f "$COMBINED_TMP"
        return 0
    fi

    rm -f "$COMBINED_TMP"
    return 1
}

# Zero-trace cleanup of all runtime, QML, legacy, and database artifacts
purge_all_mod_traces() {
    rm -rf "$DASS_QML_DIR" "$DASS_SETTINGS_DIR" "$LEGACY_IMPORT_DIR" 2>/dev/null
    rm -f "$LEGACY_PLUS_CTRL" 2>/dev/null

    DB_DIR="/fs/rwdata/storage/Databases"
    if [ -d "$DB_DIR" ]; then
        for ini in "$DB_DIR"/*.ini; do
            [ -f "$ini" ] || continue
            if grep -q "^Name=DASSModDB$" "$ini" 2>/dev/null; then
                base="${ini%.ini}"
                rm -f "${base}.ini" "${base}.sqlite" "${base}.sqlite-journal" "${base}.sqlite-wal"
                log_msg "Purged legacy DASSModDB SQLite files: ${base}.sqlite"
            fi
        done
    fi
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

for target in "$TARGET_ROOT_QML" "$TARGET_VEH_QML"; do
    [ -f "$target" ] && [ -r "$target" ] && [ -s "$target" ] \
        || abort_install "Target QML missing or unreadable: ${target}"
done

# ==============================================================================
# 5. EXECUTE ACTION_MODE
# ==============================================================================
case "$ACTION_MODE" in
    install|upgrade)
        progress 15
        for src in "$SRC_CONTROLLER" "$SRC_MENUPAGE" "$SRC_ROOT_SNIP" "$SRC_VEH_SWITCH" "$SRC_VEH_PAGE"; do
            [ -f "$src" ] && [ -r "$src" ] && [ -s "$src" ] \
                || abort_install "Missing USB file: ${src}"
        done

        IS_UPGRADE=0
        if [ -f "${MOD_STATE_DIR}/installed.txt" ] || hmi_block_has "$TARGET_ROOT_QML" "$BLOCK_NAME" || hmi_block_has "$TARGET_VEH_QML" "$BLOCK_NAME"; then
            IS_UPGRADE=1
        fi

        if [ "$ACTION_MODE" = "upgrade" ] && [ "$IS_UPGRADE" -eq 0 ]; then
            abort_install "Mod is not currently installed! Use ACTION_MODE=install."
        fi

        if [ "$IS_UPGRADE" -eq 0 ] && [ -d "$BACKUP_DIR" ]; then
            log_msg "Clearing orphaned internal backup directory from prior incomplete run..."
            rm -rf "$BACKUP_DIR"
        fi

        if [ "$IS_UPGRADE" -eq 1 ]; then
            output "Existing install detected; verifying stock backups for update..." 1
            if [ ! -f "${BACKUP_DIR}/Root.qml.bak" ] || [ ! -f "${BACKUP_DIR}/VehicleSettings.qml.bak" ] || [ ! -s "$MANIFEST_FILE" ]; then
                if [ -f "${USB_BACKUP_DIR}/Root.qml.bak" ] && [ -f "${USB_BACKUP_DIR}/VehicleSettings.qml.bak" ] && [ -s "${USB_BACKUP_DIR}/checksums.cksum" ]; then
                    log_msg "Restoring internal backup folder from USB SyncMyMod/backups/..."
                    mkdir -p "$BACKUP_DIR" || abort_install "Could not recreate internal backup directory."
                    cp -p "${USB_BACKUP_DIR}/Root.qml.bak" "${BACKUP_DIR}/Root.qml.bak" &&
                    cp -p "${USB_BACKUP_DIR}/VehicleSettings.qml.bak" "${BACKUP_DIR}/VehicleSettings.qml.bak" &&
                    cp "${USB_BACKUP_DIR}/checksums.cksum" "$MANIFEST_FILE" \
                        || abort_install "Failed restoring internal backups from USB."
                else
                    abort_install "Existing install found, but verified stock backups are missing!"
                fi
            fi

            CURRENT_CKSUM="$(cd "$BACKUP_DIR" && cksum Root.qml.bak VehicleSettings.qml.bak)"
            SAVED_CKSUM="$(cat "$MANIFEST_FILE")"
            [ "$CURRENT_CKSUM" = "$SAVED_CKSUM" ] \
                || abort_install "Existing stock backup checksum mismatch! Refusing update."

            if hmi_block_has "${BACKUP_DIR}/Root.qml.bak" "$BLOCK_NAME" || hmi_block_has "${BACKUP_DIR}/VehicleSettings.qml.bak" "$BLOCK_NAME"; then
                abort_install "Backup files contain mod markers! Refusing to proceed."
            fi
        fi

        # Validate numeric timing parameters before staging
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

        STAGE_CTRL="/tmp/DASSController.$$.qml"
        STAGE_MENU="/tmp/DASSMenuPage.$$.qml"
        STAGE_SWITCH="/tmp/vehicle_switch.$$.qml.in"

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
        output "Testing QML block injection in /tmp (dry-run)..." 1
        DRY_ROOT="/tmp/dass_dry_Root.$$.qml"
        DRY_VEH="/tmp/dass_dry_Veh.$$.qml"
        BASE_ROOT="/tmp/dass_base_Root.$$.qml"
        BASE_VEH="/tmp/dass_base_Veh.$$.qml"

        if ! cp "$TARGET_ROOT_QML" "$DRY_ROOT" ||
           ! cp "$TARGET_VEH_QML" "$DRY_VEH" ||
           ! cp "$TARGET_ROOT_QML" "$BASE_ROOT" ||
           ! cp "$TARGET_VEH_QML" "$BASE_VEH"; then
            rm -f "$STAGE_CTRL" "$STAGE_MENU" "$STAGE_SWITCH" "$DRY_ROOT" "$DRY_VEH" "$BASE_ROOT" "$BASE_VEH"
            abort_install "Failed copying QML files for /tmp dry-run."
        fi

        DRY_OK=1
        hmi_block_out "$BASE_ROOT" "$BLOCK_NAME" || DRY_OK=0
        hmi_block_out "$BASE_VEH" "$BLOCK_NAME" || DRY_OK=0
        hmi_block_out "$BASE_VEH" "$BLOCK_PAGE_NAME" || DRY_OK=0
        hmi_block_out "$BASE_VEH" "$BLOCK_IMPORT_LEGACY" || DRY_OK=0

        if [ "$DRY_OK" -eq 1 ]; then
            hmi_block_out "$DRY_VEH" "$BLOCK_IMPORT_LEGACY" || DRY_OK=0
            hmi_block_in "$DRY_ROOT" "$SRC_ROOT_SNIP" "$BLOCK_NAME" || DRY_OK=0
            hmi_block_in "$DRY_VEH" "$STAGE_SWITCH" "$BLOCK_NAME" "after:scrollableAreaContent: [" || DRY_OK=0
            hmi_block_in "$DRY_VEH" "$SRC_VEH_PAGE" "$BLOCK_PAGE_NAME" || DRY_OK=0
        fi

        # Verify surgical strip returns exact byte-for-byte un-modded baseline
        if [ "$DRY_OK" -eq 1 ]; then
            hmi_block_out "$DRY_ROOT" "$BLOCK_NAME" || DRY_OK=0
            hmi_block_out "$DRY_VEH" "$BLOCK_NAME" || DRY_OK=0
            hmi_block_out "$DRY_VEH" "$BLOCK_PAGE_NAME" || DRY_OK=0
            hmi_block_out "$DRY_VEH" "$BLOCK_IMPORT_LEGACY" || DRY_OK=0
            cmp -s "$BASE_ROOT" "$DRY_ROOT" || DRY_OK=0
            cmp -s "$BASE_VEH" "$DRY_VEH" || DRY_OK=0
        fi
        rm -f "$DRY_ROOT" "$DRY_VEH" "$BASE_ROOT" "$BASE_VEH"

        if [ "$DRY_OK" -ne 1 ]; then
            rm -f "$STAGE_CTRL" "$STAGE_MENU" "$STAGE_SWITCH"
            abort_install "Dry-run QML injection/roundtrip check failed."
        fi

        progress 45
        mkdir -p "$BACKUP_DIR" "$USB_BACKUP_DIR" || {
            rm -f "$STAGE_CTRL" "$STAGE_MENU" "$STAGE_SWITCH"
            abort_install "Could not create backup directories."
        }
        cat "$SESSION_LOG" >> "$INTERNAL_LOG" 2>/dev/null

        if [ "$IS_UPGRADE" -eq 0 ]; then
            output "Creating verified backups in rwdata and USB..." 1
            if ! cp -p "$TARGET_ROOT_QML" "${BACKUP_DIR}/Root.qml.bak" ||
               ! cp -p "$TARGET_VEH_QML" "${BACKUP_DIR}/VehicleSettings.qml.bak" ||
               ! cmp -s "$TARGET_ROOT_QML" "${BACKUP_DIR}/Root.qml.bak" ||
               ! cmp -s "$TARGET_VEH_QML" "${BACKUP_DIR}/VehicleSettings.qml.bak"; then
                rm -rf "$BACKUP_DIR"
                rm -f "$STAGE_CTRL" "$STAGE_MENU" "$STAGE_SWITCH"
                abort_install "Failed creating/verifying internal backups."
            fi

            if ! (cd "$BACKUP_DIR" && cksum Root.qml.bak VehicleSettings.qml.bak > "$MANIFEST_FILE") || [ ! -s "$MANIFEST_FILE" ]; then
                rm -rf "$BACKUP_DIR"
                rm -f "$STAGE_CTRL" "$STAGE_MENU" "$STAGE_SWITCH"
                abort_install "Failed generating backup checksum manifest."
            fi
        else
            output "Preserving verified stock backups; syncing copy to USB..." 1
        fi

        # Ensure USB stick always holds a byte-verified copy of the original stock backups
        if ! cp "${BACKUP_DIR}/Root.qml.bak" "${USB_BACKUP_DIR}/Root.qml.bak" ||
           ! cp "${BACKUP_DIR}/VehicleSettings.qml.bak" "${USB_BACKUP_DIR}/VehicleSettings.qml.bak" ||
           ! cp "$MANIFEST_FILE" "${USB_BACKUP_DIR}/checksums.cksum" ||
           ! sync ||
           ! cmp -s "${BACKUP_DIR}/Root.qml.bak" "${USB_BACKUP_DIR}/Root.qml.bak" ||
           ! cmp -s "${BACKUP_DIR}/VehicleSettings.qml.bak" "${USB_BACKUP_DIR}/VehicleSettings.qml.bak" ||
           ! cmp -s "$MANIFEST_FILE" "${USB_BACKUP_DIR}/checksums.cksum"; then
            [ "$IS_UPGRADE" -eq 0 ] && rm -rf "$BACKUP_DIR"
            rm -f "$STAGE_CTRL" "$STAGE_MENU" "$STAGE_SWITCH"
            abort_install "Mandatory USB backup verification failed! Check USB free space."
        fi
        log_msg "Verified internal and USB stock backups (Root.qml.bak, VehicleSettings.qml.bak, checksums.cksum)."

        PRE_RW_CKSUM="$(cksum "$TARGET_ROOT_QML" "$TARGET_VEH_QML")"

        progress 65
        output "Mounting filesystem RW..." 1
        safe_remount_rw

        POST_RW_CKSUM="$(cksum "$TARGET_ROOT_QML" "$TARGET_VEH_QML")"
        if [ "$PRE_RW_CKSUM" != "$POST_RW_CKSUM" ]; then
            [ "$IS_UPGRADE" -eq 0 ] && rm -rf "$BACKUP_DIR"
            rm -f "$STAGE_CTRL" "$STAGE_MENU" "$STAGE_SWITCH"
            abort_install "Overlay image shadow mismatch detected on /fs/mp."
        fi

        PRE_UPG_ROOT="/tmp/dass_pre_Root.$$.qml"
        PRE_UPG_VEH="/tmp/dass_pre_Veh.$$.qml"
        PRE_UPG_CTRL="/tmp/dass_pre_Ctrl.$$.qml"
        PRE_UPG_MENU="/tmp/dass_pre_Menu.$$.qml"
        if [ "$IS_UPGRADE" -eq 1 ]; then
            if ! cp -p "$TARGET_ROOT_QML" "$PRE_UPG_ROOT" || ! cp -p "$TARGET_VEH_QML" "$PRE_UPG_VEH"; then
                rm -f "$STAGE_CTRL" "$STAGE_MENU" "$STAGE_SWITCH" "$PRE_UPG_ROOT" "$PRE_UPG_VEH"
                abort_install "Failed snapshotting live QML files before update."
            fi
            [ -f "$TARGET_CONTROLLER" ] && cp -p "$TARGET_CONTROLLER" "$PRE_UPG_CTRL" 2>/dev/null
            [ -f "$TARGET_MENUPAGE" ] && cp -p "$TARGET_MENUPAGE" "$PRE_UPG_MENU" 2>/dev/null
        fi

        progress 80
        if [ "$IS_UPGRADE" -eq 1 ]; then
            output "Updating Auto Start/Stop files & QML blocks..." 1
        else
            output "Installing Auto Start/Stop files & QML blocks..." 1
        fi

        APPLY_OK=1
        if ! mkdir -p "$DASS_QML_DIR" "$DASS_SETTINGS_DIR" ||
           ! cp "$STAGE_CTRL" "$TARGET_CONTROLLER" ||
           ! cp "$STAGE_MENU" "$TARGET_MENUPAGE" ||
           ! chmod 644 "$TARGET_CONTROLLER" "$TARGET_MENUPAGE"; then
            APPLY_OK=0
        fi

        if [ "$APPLY_OK" -eq 1 ]; then
            hmi_block_out "$TARGET_VEH_QML" "$BLOCK_IMPORT_LEGACY" || APPLY_OK=0
        fi
        if [ "$APPLY_OK" -eq 1 ]; then
            hmi_block_in "$TARGET_ROOT_QML" "$SRC_ROOT_SNIP" "$BLOCK_NAME" || APPLY_OK=0
        fi
        if [ "$APPLY_OK" -eq 1 ]; then
            hmi_block_in "$TARGET_VEH_QML" "$STAGE_SWITCH" "$BLOCK_NAME" "after:scrollableAreaContent: [" || APPLY_OK=0
        fi
        if [ "$APPLY_OK" -eq 1 ]; then
            hmi_block_in "$TARGET_VEH_QML" "$SRC_VEH_PAGE" "$BLOCK_PAGE_NAME" || APPLY_OK=0
        fi

        if [ "$APPLY_OK" -ne 1 ] || [ ! -s "$TARGET_ROOT_QML" ] || [ ! -s "$TARGET_VEH_QML" ]; then
            if [ "$IS_UPGRADE" -eq 1 ]; then
                log_msg "Update failed mid-flight; restoring previous working state..."
                [ -f "$PRE_UPG_ROOT" ] && cp -p "$PRE_UPG_ROOT" "$TARGET_ROOT_QML" 2>/dev/null
                [ -f "$PRE_UPG_VEH" ] && cp -p "$PRE_UPG_VEH" "$TARGET_VEH_QML" 2>/dev/null
                [ -f "$PRE_UPG_CTRL" ] && cp -p "$PRE_UPG_CTRL" "$TARGET_CONTROLLER" 2>/dev/null
                [ -f "$PRE_UPG_MENU" ] && cp -p "$PRE_UPG_MENU" "$TARGET_MENUPAGE" 2>/dev/null
                rm -f "$STAGE_CTRL" "$STAGE_MENU" "$STAGE_SWITCH" "$PRE_UPG_ROOT" "$PRE_UPG_VEH" "$PRE_UPG_CTRL" "$PRE_UPG_MENU" 2>/dev/null
                abort_install "Update failed; restored previous working installation."
            else
                log_msg "Install failed mid-flight; restoring verified stock backups..."
                cp -p "${BACKUP_DIR}/Root.qml.bak" "$TARGET_ROOT_QML" 2>/dev/null
                cp -p "${BACKUP_DIR}/VehicleSettings.qml.bak" "$TARGET_VEH_QML" 2>/dev/null
                rm -rf "$DASS_QML_DIR" "$DASS_SETTINGS_DIR" "$BACKUP_DIR" 2>/dev/null
                rm -f "$STAGE_CTRL" "$STAGE_MENU" "$STAGE_SWITCH" 2>/dev/null
                abort_install "QML block apply failed; restored originals."
            fi
        fi

        # Migrate v1.0 switch.json {"enabled": true/false} -> v1.1 {"mode": 2/0, "lastEnabled": true}
        # Fresh installs initialize to factory behavior: {"mode": 0, "lastEnabled": true}
        if [ -f "$DASS_SWITCH_JSON" ]; then
            if ! grep -q '"mode"' "$DASS_SWITCH_JSON" 2>/dev/null; then
                if grep -q '"enabled"[ 	]*:[ 	]*true' "$DASS_SWITCH_JSON" 2>/dev/null; then
                    printf '{"mode":2,"lastEnabled":true}                    \n' > "$DASS_SWITCH_JSON"
                    log_msg "Migrated v1.0 switch.json (enabled=true) -> mode 2 (Persistently disabled)."
                else
                    printf '{"mode":0,"lastEnabled":true}                    \n' > "$DASS_SWITCH_JSON"
                    log_msg "Migrated v1.0 switch.json (enabled=false) -> mode 0 (Enabled after startup)."
                fi
            fi
        else
            printf '{"mode":0,"lastEnabled":true}                    \n' > "$DASS_SWITCH_JSON"
            log_msg "Initialized default switch.json -> mode 0 (Enabled after startup)."
        fi
        chmod 666 "$DASS_SWITCH_JSON" 2>/dev/null

        rm -f "$STAGE_CTRL" "$STAGE_MENU" "$STAGE_SWITCH" "$PRE_UPG_ROOT" "$PRE_UPG_VEH" "$PRE_UPG_CTRL" "$PRE_UPG_MENU" 2>/dev/null
        echo "DASS_CONTROL_${VERSION}" > "${MOD_STATE_DIR}/installed.txt"

        progress 92
        output "Setting RO permissions & checking overlay visibility..." 1
        safe_remount_ro

        if [ ! -f "$TARGET_CONTROLLER" ] || [ ! -f "$TARGET_MENUPAGE" ] ||
           ! hmi_block_has "$TARGET_ROOT_QML" "$BLOCK_NAME" ||
           ! hmi_block_has "$TARGET_VEH_QML" "$BLOCK_NAME" ||
           ! hmi_block_has "$TARGET_VEH_QML" "$BLOCK_PAGE_NAME"; then
            if [ "$IS_UPGRADE" -eq 0 ]; then
                safe_remount_rw
                cp -p "${BACKUP_DIR}/Root.qml.bak" "$TARGET_ROOT_QML" 2>/dev/null
                cp -p "${BACKUP_DIR}/VehicleSettings.qml.bak" "$TARGET_VEH_QML" 2>/dev/null
                purge_all_mod_traces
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
        DRY_ROOT="/tmp/dass_uninst_Root.$$.qml"
        DRY_VEH="/tmp/dass_uninst_Veh.$$.qml"
        cp "$TARGET_ROOT_QML" "$DRY_ROOT" && cp "$TARGET_VEH_QML" "$DRY_VEH" || {
            rm -f "$DRY_ROOT" "$DRY_VEH"
            abort_install "Failed staging QML files in /tmp for uninstall check."
        }

        if ! hmi_block_out "$DRY_ROOT" "$BLOCK_NAME" ||
           ! hmi_block_out "$DRY_VEH" "$BLOCK_NAME" ||
           ! hmi_block_out "$DRY_VEH" "$BLOCK_PAGE_NAME" ||
           ! hmi_block_out "$DRY_VEH" "$BLOCK_IMPORT_LEGACY"; then
            rm -f "$DRY_ROOT" "$DRY_VEH"
            abort_install "Surgical dry-run failed. Use ACTION_MODE=force_restore instead."
        fi
        rm -f "$DRY_ROOT" "$DRY_VEH"

        progress 60
        output "Mounting filesystem RW..." 1
        safe_remount_rw

        progress 75
        output "Removing Auto Start/Stop blocks and purging all mod files..." 1
        hmi_block_out "$TARGET_ROOT_QML" "$BLOCK_NAME" &&
        hmi_block_out "$TARGET_VEH_QML" "$BLOCK_NAME" &&
        hmi_block_out "$TARGET_VEH_QML" "$BLOCK_PAGE_NAME" &&
        hmi_block_out "$TARGET_VEH_QML" "$BLOCK_IMPORT_LEGACY" \
            || abort_install "Surgical block removal failed. Run ACTION_MODE=force_restore."

        purge_all_mod_traces

        progress 90
        output "Setting RO permissions..." 1
        safe_remount_ro

        progress 100
        output "Surgical uninstall complete! Remove USB stick to reboot." 1
        finish_and_reboot "purge_state"
        ;;

    force_restore)
        progress 25
        output "Verifying backup files and checksums..." 1

        # Prefer internal backup; automatically fall back to mandatory USB backup if needed
        SRC_BK_DIR=""
        if [ -f "${BACKUP_DIR}/Root.qml.bak" ] && [ -f "${BACKUP_DIR}/VehicleSettings.qml.bak" ] && [ -s "$MANIFEST_FILE" ]; then
            SRC_BK_DIR="$BACKUP_DIR"
        elif [ -f "${USB_BACKUP_DIR}/Root.qml.bak" ] && [ -f "${USB_BACKUP_DIR}/VehicleSettings.qml.bak" ] && [ -s "${USB_BACKUP_DIR}/checksums.cksum" ]; then
            SRC_BK_DIR="$USB_BACKUP_DIR"
            log_msg "Using verified backups from USB SyncMyMod/backups/."
        else
            abort_install "No backup files + checksums.cksum found in rwdata or USB!"
        fi

        CURRENT_CKSUM="$(cd "$SRC_BK_DIR" && cksum Root.qml.bak VehicleSettings.qml.bak)"
        SAVED_CKSUM="$(cat "${SRC_BK_DIR}/checksums.cksum")"
        [ "$CURRENT_CKSUM" = "$SAVED_CKSUM" ] \
            || abort_install "Backup checksum mismatch in ${SRC_BK_DIR}! Refusing to overwrite."

        progress 60
        output "Mounting filesystem RW..." 1
        safe_remount_rw

        progress 75
        output "Restoring original QML files & purging all mod traces..." 1
        cp -p "${SRC_BK_DIR}/Root.qml.bak" "${TARGET_ROOT_QML}.restore_tmp" &&
        mv -f "${TARGET_ROOT_QML}.restore_tmp" "$TARGET_ROOT_QML" &&
        cp -p "${SRC_BK_DIR}/VehicleSettings.qml.bak" "${TARGET_VEH_QML}.restore_tmp" &&
        mv -f "${TARGET_VEH_QML}.restore_tmp" "$TARGET_VEH_QML" || abort_install "Failed restoring QML files from backup."

        cmp -s "${SRC_BK_DIR}/Root.qml.bak" "$TARGET_ROOT_QML" || abort_install "Byte verify failed on restored Root.qml."
        cmp -s "${SRC_BK_DIR}/VehicleSettings.qml.bak" "$TARGET_VEH_QML" || abort_install "Byte verify failed on restored VehicleSettings.qml."

        purge_all_mod_traces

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
