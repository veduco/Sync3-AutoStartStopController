# Sync 3 Auto Start/Stop Control (`+10inchP`)

A persistent, native **Auto Start/Stop** menu mod for Ford Sync 3.4 vehicles equipped with the **10.1" Portrait (`+10inchP`)** display (such as the Ford Explorer ST).

Unlike VIN-locked commercial mods or blind startup timer scripts with no user interface, this open-source mod adds a factory-style **Auto Start/Stop** submenu at the top of **Settings -> Vehicle** with four selectable startup and persistence modes, persists your choice across ignition cycles and battery disconnects, and includes a verified zero-trace uninstaller.

---

## Selectable Modes

Opening **Settings -> Vehicle -> Auto Start/Stop** presents four native Sync 3 radio options:

1. **Enabled after startup** *(Default on fresh install)* — Factory behavior. Auto Start/Stop starts enabled on each ignition cycle and responds normally to the physical console button and drive modes.
2. **Disabled after startup** — Automatically turns Auto Start/Stop off once after each ignition transition to `Run`. Manual physical button presses and drive-mode changes remain untouched for the rest of that drive.
3. **Persistently disabled** — Automatically turns Auto Start/Stop off after startup (and immediately when selected while running) and keeps it off if a drive-mode change (e.g., *Sport* -> *Normal*) or accidental button press turns it back on.
4. **Remember last state** — Restores your last manual physical button selection (`On` or `Off`) after each startup, while ignoring temporary system inhibits (`IndirectDeselect` from *Sport* mode, defrost, or battery charging).

---

## Architecture & Safety Features

- **Native Sync 3 UI Integration:** Uses Ford's native `ArrowButton`, `RadioButtonGroup`, and `HmiActionModel` controls inside **Settings -> Vehicle** (`+10inchP/VehicleSettings.qml`), seamlessly hooking the top-left `↩` back button.
- **Fault-Isolated QML Loaders:** Both `Root.qml` (`DASSController.qml`) and `VehicleSettings.qml` (`DASSMenuPage.qml`) load mod components via isolated `Loader` blocks, ensuring a QML issue can never blank or brick the Sync 3 UI.
- **Lightweight Cross-Boot Persistence:** Stores your mode and remembered state in `/fs/rwdata/dass/switch.json` via `XMLHttpRequest`, surviving cold boots and battery disconnects without touching Ford SQLite databases or running background shell daemons.
- **Fail-Closed, Multi-Mod Friendly Installer (`v1.1`):**
  - Verifies prerequisites, numeric timing parameters, source readability, and `/tmp` dry-run block injection + byte-for-byte roundtrip stripping **before** mounting `/fs/mp` read-write.
  - Creates byte-verified (`cmp -s`) and checksummed (`cksum`) stock backups in `/fs/rwdata/fmods/mods/dass_eliminator/backups/` **and** mirrors a mandatory verified copy to `/SyncMyMod/backups/` on the USB drive before modifying `/fs/mp`.
  - Supports **single-pass in-place updates** (`install` auto-detects existing installs, or use `upgrade` explicitly), automatically migrating `v1.0` `switch.json` (`enabled: true` -> `Persistently disabled`) while keeping original stock backups untouched.
  - Supports **surgical block removal (`uninstall`)** via `hmi_block.sh` (preserving other mods in the same QML files) with zero-trace cleanup, plus **full backup restoration (`force_restore`)** checking internal backups first and falling back to USB backups.

---

## Prerequisites

1. **Sync 3 Jailbreak**
2. **FMods Universal Mod Installer (Daemon)**
3. **FMods Tools** (provides `instutility`, `remount_rw.sh`, and `remount_ro.sh` in `/fs/rwdata/dev`)
4. **Stock Auto Start/Stop AsBuilt (If Previously Disabled via FORScan):** Restore factory Auto Start/Stop AsBuilt values if you want normal physical console LED feedback and manual button control.

> **Compatibility Note:** This mod targets the **10.1" Portrait (`+10inchP`)** QML layout. Do not install on 8" or 10.1" Landscape layouts without adapting the target QML paths in `autoinstall.sh`.

---

## Repository & USB Structure

Copy `DONTINDX.MSA` and the `SyncMyMod` directory to the root of a **FAT32** or **exFAT** flash drive:

```text
USB Root (/fs/usb0/)
├── DONTINDX.MSA
└── SyncMyMod/
    ├── autoinstall.sh
    ├── dass_install.log              # Generated/appended on USB during runs
    ├── backups/                      # Generated on USB (mandatory verified stock backups)
    └── files/
        ├── DASSController.qml
        ├── DASSMenuPage.qml
        ├── hmi_block.sh
        ├── root_loader.qml.in
        ├── vehicle_page.qml.in
        └── vehicle_switch.qml.in
```

> **Line Endings:** All scripts, QML files, and `.qml.in` snippets use Unix (`LF`) line endings. `hmi_block.sh` automatically detects and preserves Ford's `CRLF` line endings when injecting or stripping blocks in `+10inchP` QML files.

---

## Configuration Options (`autoinstall.sh`)

At the top of `SyncMyMod/autoinstall.sh`, you can customize installer behavior, timing, and debug logging before inserting the USB drive:

| Variable | Values | Default | Description |
| :--- | :--- | :--- | :--- |
| `ACTION_MODE` | `"install"`, `"upgrade"`, `"uninstall"`, `"force_restore"` | `"install"` | `"install"`: Fresh install, or verified in-place update if already installed.<br>`"upgrade"`: Verified in-place update only (aborts if not currently installed).<br>`"uninstall"`: Surgical block removal + zero-trace cleanup.<br>`"force_restore"`: Full QML overwrite from verified stock backups + zero-trace cleanup. |
| `ALLOW_WHILE_DRIVING` | `0`, `1` | `1` | `1`: Keeps the menu and radio options accessible while the vehicle is in motion.<br>`0`: Follows standard North America driving lockout rules. |
| `SETTLE_DELAY_MS` | Integer (`>= 100`) | `1500` | Milliseconds to wait after ignition enters `Run` before pulsing the button so BCM/PCM CAN state stabilizes. |
| `PULSE_HOLD_MS` | Integer (`>= 50`) | `200` | Milliseconds to hold `AutoStartStopButton_Pressed` before sending `AutoStartStopButton_NotPressed`. |
| `VERIFY_RETRY_MS` | Integer (`>= 250`) | `2000` | Milliseconds after button release before checking whether the BCM accepted the state change. |
| `MAX_RETRIES` | Integer (`>= 0`) | `3` | Maximum bounded verification retries if the BCM ignored an early post-start press. |
| `DEBUG_LOGGING` | `0`, `1` | `0` | `1`: Emits `[DASSMod]` / `[DASSMod-UI]` state transition and timer trace messages via QML `console.log()`. |

---

## Installation & Updating

### Fresh Install
1. Verify `ACTION_MODE="install"` is set in `SyncMyMod/autoinstall.sh`.
2. Unplug any other USB devices in the vehicle, turn ignition on (or start the engine), and wait for Sync 3 to finish booting.
3. Insert your prepared USB drive into the Sync 3 USB port.
4. Wait for the FMods Installer progress screen to reach `100%`, then remove the USB drive when prompted to reboot.
5. Open **Settings -> Vehicle -> Auto Start/Stop** and choose your preferred mode (fresh installs default to **Enabled after startup**).

### In-Place Update (`install` or `upgrade`)
To upgrade from `v1.0` to `v1.1` (or apply updated timing options) in a single USB pass:
1. Replace `SyncMyMod/` on your USB drive with the `v1.1` files (`ACTION_MODE="install"` or `ACTION_MODE="upgrade"`).
2. Insert the USB drive into Sync 3 and remove it when prompted to reboot.
3. Existing stock backups are verified against `checksums.cksum` and never overwritten, and `v1.0` `switch.json` (`enabled: true`) migrates automatically to **Persistently disabled**.

---

## Uninstallation & Recovery

### Option 1: Surgical Uninstall (Recommended — Preserves Other Mods)
Strips **only** this mod's `// mod-begin` blocks from `Root.qml` and `VehicleSettings.qml`, purges `/fs/mp/fordhmi/qml/dass/` and `/fs/rwdata/dass/`, and archives the verified log to the USB stick:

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

## Logs & Backups

- **USB log (cumulative, byte-verified):** `/SyncMyMod/dass_install.log`
- **USB stock backups (mandatory mirror):** `/SyncMyMod/backups/` (`Root.qml.bak`, `VehicleSettings.qml.bak`, `checksums.cksum`)
- **Internal storage (retained while installed, purged on uninstall/restore once USB log is verified):** `/fs/rwdata/fmods/mods/dass_eliminator/`

---

## Disclaimer

Modifying Sync 3 system files carries inherent risk. Always maintain clean APIM backups and use at your own risk. Not affiliated with or endorsed by Ford Motor Company.
