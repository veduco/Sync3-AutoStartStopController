import QtQuick 2.0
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
    visible: pageActive

    // Configured by autoinstall.sh at install time
    readonly property bool allowWhileDriving: true
    readonly property int pulseHoldMs: 200
    readonly property bool debugLogging: false

    // Assigned by Loader in VehicleSettings.qml
    property Item hostView: null
    property bool pageActive: false
    property string savedTitle: ""
    property bool _signalBackHooked: false

    readonly property bool drivingRestricted: hostView ? Boolean(hostView.drivingRestrictionsActive) : false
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

    function _setMainListVisible(vis) {
        if (!hostView || !hostView.flickable) return;
        if (hostView.flickable.parent) {
            hostView.flickable.parent.visible = vis;
        } else {
            hostView.flickable.visible = vis;
        }
    }

    function _installSignalBackHookIfSupported() {
        if (!hostView || _signalBackHooked) return;

        // +10inchL SettingsView uses backOneStep property + back() signal
        if ("backOneStep" in hostView && hostView.back && typeof hostView.back.connect === "function") {
            hostView.back.connect(function() {
                if (menuPage.pageActive) {
                    menuPage.closeSubpage();
                }
            });
            _signalBackHooked = true;
            _dbg("Installed +10inchL signal back hook");
        }
    }

    function openSubpage() {
        if (!hostView || pageActive) return;
        _installSignalBackHookIfSupported();
        savedTitle = hostView.viewTitle || "";
        if ("backOneStep" in hostView) {
            hostView.backOneStep = false;
        }
        pageActive = true;
        _setMainListVisible(false);
        hostView.viewTitle = qsTr("Auto Start/Stop");
        _read();
    }

    function closeSubpage() {
        if (!pageActive) return;
        pageActive = false;
        _setMainListVisible(true);
        if (hostView) {
            hostView.viewTitle = savedTitle !== "" ? savedTitle : qsTr("Vehicle");
            if ("backOneStep" in hostView) {
                hostView.backOneStep = true;
            }
        }
    }

    onHostViewChanged: {
        if (hostView) {
            _installSignalBackHookIfSupported();
        }
    }

    // Intercepts top-left Back button taps on base / +10inchP / +lincoln-MY20 without reassigning hostView.back
    Item {
        id: backBtnOverlay
        readonly property bool activeOverlay: menuPage.pageActive && !menuPage._signalBackHooked &&
                                              Boolean(menuPage.hostView && menuPage.hostView.backButton)
        parent: activeOverlay ? menuPage.hostView.backButton : menuPage
        anchors.fill: parent
        z: 1000
        visible: activeOverlay

        MouseArea {
            anchors.fill: parent
            enabled: backBtnOverlay.activeOverlay
            onClicked: menuPage.closeSubpage()
        }
    }

    Connections {
        target: menuPage.hostView
        onShownChanged: {
            if (menuPage.hostView && !menuPage.hostView.shown && menuPage.pageActive) {
                menuPage.closeSubpage();
            }
        }
    }

    function _parseConfig(txt) {
        var m = /"mode"\s*:\s*([0-3])/.exec(txt || "");
        currentMode = m ? Number(m[1]) : 0;

        if (/"lastEnabled"\s*:\s*false/.test(txt || "")) {
            rememberedEnabled = false;
        } else {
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
            // 20 trailing spaces overwrite leftover tail bytes if QNX local-file PUT writes without O_TRUNC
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
            if (isSelected) {
                rememberedEnabled = true;
            } else if (isDeselected) {
                rememberedEnabled = false;
            }
        }

        currentMode = newMode;
        radioButtonGrp.syncToSource();
        _write(currentMode, rememberedEnabled);

        if (newMode === 2 && isRun && isSelected) {
            _pulseDisableImmediate();
        }
    }

    Component.onCompleted: _read()

    Scrollable {
        id: subpageScrollable
        anchors.fill: parent
        anchors.topMargin: UiTheme.styleRoot.generalMarginSmall
        pageScrollingEnabled: true

        RadioButtonGroup {
            id: radioButtonGrp
            objectName: "AutoStartStop_radioButtonGrp"
            repeaterObjectName: "AutoStartStop_radioButtonGrp_repeater"

            driverRestrictedRadioButton: !menuPage.allowWhileDriving && menuPage.drivingRestricted
            moreInfoRadioButtonVisible: false
            model: actionModel
            initialSourceValue: menuPage.currentMode
            numberOfLines: 1

            onInitialSourceValueChanged: radioButtonGrp.syncToSource()
        }
    }

    HmiActionModel {
        id: actionModel
        viewActive: menuPage.pageActive && Boolean(menuPage.hostView && menuPage.hostView.shown)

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
