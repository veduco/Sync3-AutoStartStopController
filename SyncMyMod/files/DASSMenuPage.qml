import QtQuick 2.6
import HmiGui 1.0
import HmiGuiFramework 1.0
import HmiGuiFramework.Controls 1.0
import Hmi.Ford 1.0
import Hmi.Ford.Controls 1.0
import Hmi.Ford.Controls.Settings 1.0
import AL2HMIBridge 1.0 as AL2HMIBridge

Item {
    id: menuPage
    anchors.fill: parent

    // Configured by autoinstall.sh at install time
    readonly property bool allowWhileDriving: true
    readonly property int pulseHoldMs: 200
    readonly property bool debugLogging: false

    // Bound by Loader in VehicleSettings.qml
    property bool pageActive: false
    property bool drivingRestricted: false

    readonly property string _url: "file:///fs/rwdata/dass/switch.json"

    // Modes:
    //   0 = Enabled after startup (default)
    //   1 = Disabled after startup
    //   2 = Persistently disabled
    //   3 = Remember last state
    property int currentMode: 0
    property bool rememberedEnabled: true
    property bool pulseInFlight: false

    function _dbg(msg) {
        if (debugLogging) console.log("[DASSMod-UI] " + msg);
    }

    function _parseConfig(txt) {
        var m = /"mode"\s*:\s*([0-3])/.exec(txt || "");
        if (m) {
            currentMode = Number(m[1]);
        } else if (/"enabled"\s*:\s*true/.test(txt || "")) {
            currentMode = 2; // Migrate v1.0 enabled -> Persistently disabled
        } else {
            currentMode = 0; // Fresh install default -> Enabled after startup
        }

        if (/"lastEnabled"\s*:\s*false/.test(txt || "")) {
            rememberedEnabled = false;
        } else if (/"lastEnabled"\s*:\s*true/.test(txt || "")) {
            rememberedEnabled = true;
        }
    }

    function _read() {
        var x = new XMLHttpRequest();
        x.onreadystatechange = function() {
            if (x.readyState !== XMLHttpRequest.DONE) return;
            menuPage._parseConfig(x.responseText || "");
            radioButtonGrp.syncToSource();
        };
        try {
            x.open("GET", _url);
            x.send();
        } catch (e) {
            radioButtonGrp.syncToSource();
        }
    }

    function _write(modeVal, lastEnVal) {
        try {
            var payload = JSON.stringify({
                mode: modeVal,
                lastEnabled: lastEnVal
            }) + "                    ";
            var x = new XMLHttpRequest();
            x.open("PUT", _url);
            x.send(payload);
            _dbg("Saved switch.json: mode=" + modeVal + " lastEnabled=" + lastEnVal);
        } catch (e) {}
    }

    function _pulseDisableImmediate() {
        if (pulseInFlight) return;
        pulseInFlight = true;
        _dbg("Persistently disabled selected while Run+Selected; pulsing OFF");
        AL2HMIBridge.driverAssistSource.autoStartStopButtonPressed(
            AL2HMIBridge.DriverAssistSource.AutoStartStopButton_Pressed
        );
        uiPulseReleaseTimer.restart();
    }

    Timer {
        id: uiPulseReleaseTimer
        interval: menuPage.pulseHoldMs
        repeat: false
        onTriggered: {
            AL2HMIBridge.driverAssistSource.autoStartStopButtonPressed(
                AL2HMIBridge.DriverAssistSource.AutoStartStopButton_NotPressed
            );
            menuPage.pulseInFlight = false;
        }
    }

    function selectMode(newMode) {
        var isRun = (AL2HMIBridge.globalSource.vehicleIgnitionStatus === AL2HMIBridge.GlobalSource.VehicleIgnitionStatus_Run);
        var assStatus = AL2HMIBridge.driverAssistSource.autoStartStopStatus;
        var isSelected = (assStatus === AL2HMIBridge.DriverAssistSource.AutoStartStopStatus_Selected);
        var isDeselected = (assStatus === AL2HMIBridge.DriverAssistSource.AutoStartStopStatus_Deselected);

        if (newMode === 3 && isRun) {
            // Capture current explicit live state immediately when Remember last state is chosen
            if (isSelected) {
                rememberedEnabled = true;
            } else if (isDeselected) {
                rememberedEnabled = false;
            }
        }

        currentMode = newMode;
        radioButtonGrp.syncToSource();
        _write(currentMode, rememberedEnabled);

        // Only Mode 2 (Persistently disabled) acts immediately when selected mid-drive
        if (newMode === 2 && isRun && isSelected) {
            _pulseDisableImmediate();
        }
    }

    onPageActiveChanged: {
        if (pageActive) _read();
    }

    Component.onCompleted: _read()

    RadioButtonGroup {
        id: radioButtonGrp
        objectName: "AutoStartStop_radioButtonGrp"
        repeaterObjectName: "AutoStartStop_radioButtonGrp_repeater"

        anchors.fill: parent
        anchors.leftMargin: UiTheme.styleRoot.globalMarginWide
        anchors.topMargin: UiTheme.styleRoot.generalMarginMedium

        driverRestrictedRadioButton: !menuPage.allowWhileDriving && menuPage.drivingRestricted
        moreInfoRadioButtonVisible: false
        model: actionModel
        initialSourceValue: menuPage.currentMode
        numberOfLines: 1

        onInitialSourceValueChanged: radioButtonGrp.syncToSource()
    }

    HmiActionModel {
        id: actionModel
        viewActive: menuPage.pageActive

        HmiAction {
            name: qsTr("Enabled after startup")
            actionName: "AutoStartStop_EnabledAfterStartup"
            data: 0
            onTriggered: menuPage.selectMode(0)
        }
        HmiAction {
            name: qsTr("Disabled after startup")
            actionName: "AutoStartStop_DisabledAfterStartup"
            data: 1
            onTriggered: menuPage.selectMode(1)
        }
        HmiAction {
            name: qsTr("Persistently disabled")
            actionName: "AutoStartStop_PersistentlyDisabled"
            data: 2
            onTriggered: menuPage.selectMode(2)
        }
        HmiAction {
            name: qsTr("Remember last state")
            actionName: "AutoStartStop_RememberLastState"
            data: 3
            onTriggered: menuPage.selectMode(3)
        }
    }
}
