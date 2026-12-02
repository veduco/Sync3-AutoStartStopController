# Sync 3 Auto Stop/Start Eliminator (`+10inchP`)

A persistent, real-time **Auto Stop/Start Eliminator** software mod for Ford Sync 3.4 vehicles equipped with the **10.1" Portrait (`+10inchP`)** display (such as the Ford Explorer ST).

Unlike blind startup timer scripts that hard-disable Auto Stop/Start with no user interface, this mod adds a native **Auto Stop/Start Eliminator** switch directly inside **Settings -> Vehicle**, persists your preference across ignition cycles and battery disconnects, and acts in real time when toggled.

---

## Features

- **Native Sync 3 UI Integration:** Adds an **Auto Stop/Start Eliminator** toggle switch with an info popup at the top of **Settings -> Vehicle** (`+10inchP/VehicleSettings.qml`).
- **Fault-Isolated Background Controller:** `Root.qml` loads `DASSController.qml` via a 3-line Qt `Loader`, ensuring a script error can never blank or brick the Sync 3 UI.
- **Lightweight Cross-Boot Persistence:** Stores your toggle state in `/fs/rwdata/dass/switch.json` via `XMLHttpRequest` (`QtQuick 2.0`), surviving cold boots and battery disconnects without touching Ford system databases, SQLite, or background shell daemons.
- **Event-Driven, State-Checked Button Emulation:** Listens natively to `AL2HMIBridge` Qt signals (zero background polling) and always verifies `autoStartStopStatus === AutoStartStopStatus_Selected` before sending a simulated button press -> release pulse. If the engine is off or Auto Stop/Start is already off (`Deselected` or `IndirectDeselect`), it never sends redundant pulses or accidentally toggles it back on.
- **Real-Time Activation & Drive-Mode Recovery:**
  - **Toggled ON (Ignition On / Engine Off):** Saves your preference immediately and waits until the engine actually starts before pulsing Auto Stop/Start off.
  - **Toggled ON (Engine Running):** Immediately disables Auto Stop/Start, and automatically suppresses it after every future engine start, accidental console button press, or mid-drive mode change (e.g., switching from *Sport* back to *Normal*).
  - **Toggled OFF:** Stops automatic interception immediately and restores full manual control via your physical console button (with an optional installer flag to immediately re-enable Auto Stop/Start on toggle-off).
- **Fail-Closed, Multi-Mod Friendly Installer:**
  - Verifies prerequisites, numeric timing parameters, source readability, and `/tmp` dry-run block injection + byte-for-byte roundtrip stripping **before** mounting `/fs/mp` read-write.
  - Creates byte-verified (`cmp -s`) and checksummed (`cksum`) stock backups in `/fs/rwdata/fmods/mods/dass_eliminator/backups/` **and** mirrors a mandatory verified copy to `/SyncMyMod/backups/` on the USB drive before modifying `/fs/mp`.
  - Supports **in-place updates** (`install` auto-detects existing installs, or use `upgrade` explicitly) while preserving your original stock backups and `switch.json` toggle state.
  - Supports **surgical block removal (`uninstall`)** via `hmi_block.sh` (preserving other mods in the same QML files) with zero-trace cleanup, plus **full backup restoration (`force_restore`)** that checks internal backups first and falls back to USB backups.
  - Appends and byte-verifies (`cmp -s`) installation/uninstallation logs to `/SyncMyMod/dass_install.log` on the USB stick before purging internal state on uninstall.

---

## Prerequisites

1. **Sync 3 Jailbreak**
2. **FMods Universal Mod Installer (Daemon)**
3. **FMods Tools** (provides `instutility`, `remount_rw.sh`, and `remount_ro.sh` in `/fs/rwdata/dev`)
4. **Stock Auto Stop/Start AsBuilt (If Previously Disabled via FORScan):** If Auto Stop/Start was previously disabled at the module/BMS level via FORScan, restore factory Auto Stop/Start AsBuilt values if you want normal physical console LED feedback and manual button control when the Eliminator switch is turned OFF.

> **Compatibility Note:** This mod targets the **10.1" Portrait (`+10inchP`)** QML layout. Do not install on 8" or 10.1" Landscape layouts without adapting the target QML paths in `autoinstall.sh`.

---

## Repository & USB Structure

To prepare an installation USB drive (formatted as **FAT32** or **exFAT**), copy `DONTINDX.MSA` and the `SyncMyMod` directory to the root of the flash drive:

```text
USB Root (/fs/usb0/)
├── DONTINDX.MSA
└── SyncMyMod/
    ├── autoinstall.sh
    ├── dass_install.log              # Generated/appended on USB during runs
    ├── backups/                      # Generated on USB (mandatory verified stock backups)
    └── files/
        ├── DASSController.qml
        ├── hmi_block.sh
        ├── root_loader.qml.in
        ├── vehicle_import.qml.in
        └── vehicle_switch.qml.in
```

> **Line Endings:** All scripts and snippet files use Unix (`LF`) line endings. `hmi_block.sh` automatically detects and preserves Ford's `CRLF` line endings when injecting or stripping blocks in `+10inchP` QML files.

---

## Configuration Options (`autoinstall.sh`)

At the top of `SyncMyMod/autoinstall.sh`, you can customize behavior, timing, and debug logging before inserting the USB drive:

| Variable | Values | Default | Description |
| :--- | :--- | :--- | :--- |
| `ACTION_MODE` | `"install"`, `"upgrade"`, `"uninstall"`, `"force_restore"` | `"install"` | `"install"`: Fresh install, or verified in-place update if already installed.<br>`"upgrade"`: Verified in-place update only (aborts if not currently installed).<br>`"uninstall"`: Surgical block removal + zero-trace cleanup.<br>`"force_restore"`: Full QML overwrite from verified stock backups + zero-trace cleanup. |
| `REENABLE_ON_TOGGLE_OFF` | `0`, `1` | `0` | `0`: Switching the toggle OFF stops auto-disabling and leaves the current engine cycle untouched.<br>`1`: Switching the toggle OFF while running immediately pulses the button once to re-enable Auto Stop/Start. |
| `ALLOW_WHILE_DRIVING` | `0`, `1` | `1` | `1`: Keeps the toggle active and editable while the vehicle is in motion.<br>`0`: Follows standard North America driving lockout rules. |
| `SETTLE_DELAY_MS` | Integer (`>= 100`) | `1500` | Milliseconds to wait after engine start / `Selected` transition before pulsing the button so BCM/PCM CAN state stabilizes. |
| `PULSE_HOLD_MS` | Integer (`>= 50`) | `200` | Milliseconds to hold `AutoStartStopButton_Pressed` before sending `AutoStartStopButton_NotPressed`. |
| `VERIFY_RETRY_MS` | Integer (`>= 250`) | `2000` | Milliseconds after button release before checking whether the BCM accepted the state change. |
| `MAX_RETRIES` | Integer (`>= 0`) | `3` | Maximum bounded verification retries if the BCM ignored an early post-crank press. |
| `DEBUG_LOGGING` | `0`, `1` | `0` | `1`: Emits `[DASSMod]` / `[DASSMod-UI]` state transition and timer trace messages via QML `console.log()`. |

---

## Installation & Updating

### Fresh Install
1. Verify `ACTION_MODE="install"` (and any desired tuning options) is set in `SyncMyMod/autoinstall.sh`.
2. Unplug any other USB devices in the vehicle, turn the vehicle on (ignition on or engine running), and wait for Sync 3 to finish booting.
3. Insert your prepared USB drive into the Sync 3 USB port.
4. Wait for the FMods Installer progress screen to reach `100%`, then remove the USB drive when prompted to reboot.
5. Once rebooted, open **Settings -> Vehicle** and toggle **Auto Stop/Start Eliminator** ON (first item at the top of the list).

### In-Place Update (`install` or `upgrade`)
To update to a newer version or change configuration flags (such as timing or `REENABLE_ON_TOGGLE_OFF`) without uninstalling first:
1. Update the files on your USB drive and leave `ACTION_MODE="install"` (auto-detects existing installs) or set `ACTION_MODE="upgrade"` (strict update-only mode).
2. Insert the USB drive into Sync 3 and remove it when prompted to reboot.
3. The installer verifies your original stock backups against `checksums.cksum` (never overwriting stock backups with modded files), updates the controller and QML blocks in place, and preserves your current `switch.json` toggle state.

---

## Uninstallation & Recovery

### Option 1: Surgical Uninstall (Recommended — Preserves Other Mods)
Strips **only** the `// mod-begin dass-eliminator` blocks from `Root.qml` and `VehicleSettings.qml` without touching unrelated modifications made by other mods, purges all mod files and `/fs/rwdata/dass/`, and archives the verified log to the USB stick:

1. Edit `SyncMyMod/autoinstall.sh` on your USB drive and set:
   ```sh
   ACTION_MODE="uninstall"
   ```
2. Insert the USB drive into Sync 3 and remove it when prompted to reboot.

### Option 2: Full Backup Restore (`force_restore`)
Restores the exact checksum-verified pre-install backups (checking `/fs/rwdata/fmods/mods/dass_eliminator/backups/` first, and automatically falling back to `/SyncMyMod/backups/` on the USB drive if internal backups are missing) and purges all mod traces:

1. Edit `SyncMyMod/autoinstall.sh` on your USB drive and set:
   ```sh
   ACTION_MODE="force_restore"
   ```
2. Insert the USB drive into Sync 3 and remove it when prompted to reboot.

---

## How It Works Under the Hood

1. **Decoupled, Fault-Isolated Architecture:**
   - `Root.qml` injects a 3-line `Loader` pointing to `file:///fs/mp/fordhmi/qml/dass/DASSController.qml`.
   - `VehicleSettings.qml` injects a native `SettingsSwitch` that reads/writes `/fs/rwdata/dass/switch.json` and fires an immediate one-shot pulse via `AL2HMIBridge` if toggled while the engine is running.
   - `DASSController.qml` listens in the background to `AL2HMIBridge.globalSource` (`onVehicleIgnitionStatusChanged`) and `AL2HMIBridge.driverAssistSource` (`onAutoStartStopStatusChanged`), reading `switch.json` on startup and on state transitions.
2. **Safe Signal Sequence:**
   - Waits `SETTLE_DELAY_MS` (`1500ms` default) after both `VehicleIgnitionStatus_Run` and `AutoStartStopStatus_Selected` are true, then re-checks `switch.json` before firing.
   - Calls `AL2HMIBridge.driverAssistSource.autoStartStopButtonPressed(AutoStartStopButton_Pressed)`, releases after `PULSE_HOLD_MS` (`200ms` default) with `AutoStartStopButton_NotPressed`, and runs up to `MAX_RETRIES` (`3` default) verification checks (`VERIFY_RETRY_MS` / `2000ms` apart).

---

## Logs & Backups

Every run writes a timestamped execution log and verifies byte-for-byte integrity (`cmp -s`) onto the USB stick:
- **USB log (cumulative across runs):** `/SyncMyMod/dass_install.log`
- **USB stock backups (mandatory mirror):** `/SyncMyMod/backups/` (`Root.qml.bak`, `VehicleSettings.qml.bak`, `checksums.cksum`)
- **Internal storage (retained while installed, purged on uninstall/restore once USB log is verified):** `/fs/rwdata/fmods/mods/dass_eliminator/`

---

## Disclaimer

Modifying Sync 3 system files carries inherent risk. Always maintain clean APIM backups and use at your own risk. Not affiliated with or endorsed by Ford Motor Company.
