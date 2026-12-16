# Sync 3 Auto Start/Stop Control (v2.0)

Software-only **Auto Start/Stop** mode controller for jailbroken Ford / Lincoln **Sync 3.4** APIMs using **FMods Tools**.

Instead of a single on/off toggle or physical dash wiring bypass, v2.0 adds a native **Auto Start/Stop** subpage directly inside **Settings -> Vehicle** with four selectable behaviors powered by Sync 3's internal `AL2HMIBridge.driverAssistSource` CAN/HMI signal interface.

---

## Tested Hardware & Compatibility Notice

* **Verified Hardware / Build:** Tested on **Sync 3.4 Build 25067** (`3.4.25067`) with a **10.1" Portrait (`+10inchP`)** display (Ford Explorer ST).
* **Multi-Layout Architecture (Unverified on Other Screens):** v2.0 dynamically detects and hooks the standard Sync 3.4 `VehicleSettings.qml` layout variants (`8"` base, `10.1"` Portrait `+10inchP`, `10.1"` Landscape `+10inchL`, and Lincoln `+lincoln-MY20`) and loads its background controller through the shared `FullscreenStatusBar.qml` component. While built to support all four layouts, **8", 10.1" Landscape, Lincoln MY20, and other Sync 3.4 builds have not yet been physically tested**—verify backups before use.

### Important: Overlay Mods (YAFC, Theme/Camera Overlays) & Upgrading from v1.x

1. **Remove Before Installing Overlay-Generating Mods (e.g., YAFC):**
   Mods such as **YAFC** (Yet Another Ford Camera) and certain theme packages snapshot live `/fs/mp` QML files at install time to build read-only QNX mount images (`/fs/images/overlay_*.img`) mounted with `-o before`.
   * **Uninstall Auto Start/Stop Control fully (`ACTION_MODE="uninstall"`) *before* installing, updating, or rebuilding overlay-generating mods like YAFC.**
   * Once YAFC (or another overlay mod) is installed and its overlay image is built from clean stock files, you can install Auto Start/Stop Control v2.0 afterward. Because v2.0 hooks `FullscreenStatusBar.qml` and `VehicleSettings.qml` rather than `Root.qml`, it generally coexists cleanly with `overlay_crack.img` and YAFC when installed in that order.
2. **Upgrading from v1.0 / v1.1:**
   Direct migration from `v1.x` is intentionally blocked. Run `ACTION_MODE="uninstall"` using your prior uninstaller (and rebuild any overlay mod installed on top of `v1.x`) before installing `v2.0`.

---

## Operating Modes

Navigate to **Settings -> Vehicle -> Auto Start/Stop** to choose one of four modes:

1. **Enabled after startup** *(Default)*
   Factory behavior. Auto Start/Stop remains enabled at every ignition start.
2. **Disabled after startup**
   Sends a single virtual Auto Start/Stop button press once per `Run` ignition cycle after a brief CAN settle delay (`1500ms` default). You remain free to manually turn Auto Start/Stop back on using the physical dash button during that drive.
3. **Persistently disabled**
   Suppresses Auto Start/Stop whenever the vehicle is in `Run`. Selecting this mode while the engine is running immediately disables Auto Start/Stop, and attempts to re-enable it during `Run` are automatically turned back off.
4. **Remember last state**
   Restores whichever Auto Start/Stop state (`Enabled` or `Disabled`) was active during your previous drive, and tracks manual presses of the physical dash button during `Run` across ignition cycles.

---

## Safety & Fail-Closed Installer Design

* **Read-Only Preflight & Dry-Run Roundtrip:** Validates FMods Tools, required QNX binaries, QML block injection, and byte-for-byte block removal roundtrips before mounting `/fs/mp` read-write.
* **Dual Checksummed Stock Backups:** Saves stock QML backups and a `cksum` manifest to both `/fs/rwdata/fmods/mods/dass_eliminator/backups/` and `/SyncMyMod/backups/` on your USB drive before modifying `/fs/mp`.
* **Overlay Shadow Mismatch Guard:** Compares pre-remount and post-remount checksums on every target QML file after `remount_rw.sh` unmounts `/fs/images/overlay*.img`. If an overlay shadows any target QML file, installation aborts cleanly without writing to `/fs/mp`.
* **Singleton Runtime Lock (`dass_lock.js`):** Engine-wide `.pragma library` lock prevents duplicate CAN button actuation if `DASSController.qml` is instantiated more than once.

---

## USB Directory Layout

Format a USB flash drive as **FAT32** or **exFAT** with the following structure:

```text
<USB_ROOT>/
├── DONTINDX.MSA
└── SyncMyMod/
    ├── autoinstall.sh
    └── files/
        ├── DASSController.qml
        ├── DASSMenuPage.qml
        ├── dass_lock.js
        ├── hmi_block.sh
        ├── root_loader.qml.in
        ├── vehicle_page.qml.in
        └── vehicle_switch.qml.in
```

> **Line Endings:** Ensure all `.sh`, `.qml`, `.js`, and `.in` files use Unix **`LF`** line endings (not Windows `CRLF`).

---

## Configuration & Usage

Edit the configuration block at the top of `SyncMyMod/autoinstall.sh` before inserting the USB drive into Sync 3:

```sh
# ACTION_MODE:
#   "install"       = Fresh v2.0 install or in-place v2.0 re-install ("fix forward")
#   "upgrade"       = Verified in-place v2.0 update only (aborts if v2.0 is not installed)
#   "uninstall"     = Surgical v2.0 block removal across all targets + zero-trace cleanup
#   "force_restore" = Overwrite target QML files from verified v2.0 backups + zero-trace cleanup
ACTION_MODE="install"

# ALLOW_WHILE_DRIVING:
#   1 = Allow opening and changing Auto Start/Stop settings while driving (default)
#   0 = Enforce standard driving restrictions
ALLOW_WHILE_DRIVING=1

# TIMING & DEBUG TUNING (Advanced / Optional):
SETTLE_DELAY_MS=1500
PULSE_HOLD_MS=200
VERIFY_RETRY_MS=2000
MAX_RETRIES=3
DEBUG_LOGGING=0
```

### Installing
1. Confirm your APIM is jailbroken and has **FMods Tools** (`mods_tools`) installed.
2. Set `ACTION_MODE="install"` in `SyncMyMod/autoinstall.sh`.
3. Turn the vehicle ignition on, wait for Sync 3 to finish booting, and insert the USB stick.
4. Wait for the `100%` prompt (`Auto Start/Stop Control v2.0 installed! Remove USB stick to reboot.`), remove the USB stick, and let Sync 3 reboot.
5. Keep a copy of the generated `SyncMyMod/backups/` folder and `SyncMyMod/dass_install.log` from your USB stick in a safe place.

### Uninstalling (Required Before Installing Overlay Mods or Sync Updates)
1. Set `ACTION_MODE="uninstall"` in `SyncMyMod/autoinstall.sh` (surgically removes `dass-eliminator` blocks while preserving other non-overlay QML edits) or `ACTION_MODE="force_restore"` (restores full original `.bak` files verified against `checksums.cksum`).
2. Insert the USB stick into Sync 3, wait for `100%`, and remove the USB stick when prompted to reboot.
3. Mod QML files (`/fs/mp/fordhmi/qml/dass/`), persistent config (`/fs/rwdata/dass/`), and internal state (`/fs/rwdata/fmods/mods/dass_eliminator/`) are purged automatically.

---

## File Locations on Sync 3

| Path | Purpose |
| :--- | :--- |
| `/fs/mp/fordhmi/imports/Hmi/Ford/FullscreenStatusBar.qml` | Global non-shadowed host loading `DASSController.qml` once at boot |
| `/fs/mp/fordhmi/qml/hmisettings/vehicle/[+<layout>/]VehicleSettings.qml` | Injects the `Auto Start/Stop` menu button and `DASSMenuPage.qml` loader |
| `/fs/mp/fordhmi/qml/dass/DASSController.qml` | Background ignition/status monitor and CAN button pulse state machine |
| `/fs/mp/fordhmi/qml/dass/dass_lock.js` | Engine-wide `.pragma library` singleton failsafe |
| `/fs/mp/fordhmi/qml/dass/DASSMenuPage.qml` | Native 4-option `RadioButtonGroup` settings subpage |
| `/fs/rwdata/dass/switch.json` | Persistent user configuration (`mode` and `lastEnabled`) |
| `/fs/rwdata/fmods/mods/dass_eliminator/backups/` | Internal stock `.bak` files and `checksums.cksum` manifest |
