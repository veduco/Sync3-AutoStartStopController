import QtQuick 2.0
import AL2HMIBridge 1.0 as AL2HMIBridge

Item {
    id: controller
    visible: false

    // Configured by autoinstall.sh at install time
    readonly property int settleDelayMs: 1500
    readonly property int pulseHoldMs: 200
    readonly property int verifyRetryMs: 2000
    readonly property int maxRetries: 3
    readonly property bool debugLogging: false

    readonly property string _url: "file:///fs/rwdata/dass/switch.json"

    // Modes:
    //   0 = Enabled after startup (factory default)
    //   1 = Disabled after startup (one-shot per Run ignition cycle)
    //   2 = Persistently disabled (continuous suppression during Run)
    //   3 = Remember last state (restore lastEnabled on Run, track manual toggles afterward)
    property int mode: 0
    property bool lastEnabled: true
    property bool stateLoaded: false

    property bool startupHandledForCycle: false
    property bool startupPhaseActive: false
    property bool pulseInFlight: false
    property int retryCount: 0
    property int readSeq: 0

    function dbg(msg) {
        if (debugLogging) {
            console.log("[DASSMod] " + msg);
        }
    }

    function isIgnitionRun() {
        return AL2HMIBridge.globalSource.vehicleIgnitionStatus === AL2HMIBridge.GlobalSource.VehicleIgnitionStatus_Run;
    }

    function isAssSelected() {
        return AL2HMIBridge.driverAssistSource.autoStartStopStatus === AL2HMIBridge.DriverAssistSource.AutoStartStopStatus_Selected;
    }

    function isAssExplicitlyDeselected() {
        return AL2HMIBridge.driverAssistSource.autoStartStopStatus === AL2HMIBridge.DriverAssistSource.AutoStartStopStatus_Deselected;
    }

    function parseConfig(txt) {
        var m = /"mode"\s*:\s*([0-3])/.exec(txt || "");
        if (m) {
            mode = Number(m[1]);
        } else if (/"enabled"\s*:\s*true/.test(txt || "")) {
            mode = 2; // Legacy v1.0 fallback
        } else {
            mode = 0; // Fresh install default -> Enabled after startup
        }

        if (/"lastEnabled"\s*:\s*false/.test(txt || "")) {
            lastEnabled = false;
        } else if (/"lastEnabled"\s*:\s*true/.test(txt || "")) {
            lastEnabled = true;
        }
    }

    function saveRememberedState(enabledVal) {
        lastEnabled = enabledVal;
        try {
            var payload = JSON.stringify({
                mode: controller.mode,
                lastEnabled: enabledVal
            }) + "                    ";
            var x = new XMLHttpRequest();
            x.open("PUT", _url);
            x.send(payload);
            dbg("Updated remembered lastEnabled=" + enabledVal);
        } catch (e) {}
    }

    function readStateAndEvaluate(fromStatusChange) {
        var mySeq = ++readSeq;
        var x = new XMLHttpRequest();
        x.onreadystatechange = function() {
            if (x.readyState !== XMLHttpRequest.DONE) return;
            if (mySeq !== controller.readSeq) return;
            controller.parseConfig(x.responseText || "");
            controller.stateLoaded = true;
            controller.dbg("Config: mode=" + controller.mode + " lastEnabled=" + controller.lastEnabled +
                           " startupHandled=" + controller.startupHandledForCycle);
            if (fromStatusChange) {
                controller.handlePostReadStatusChange();
            } else {
                controller.evaluateAction();
            }
        };
        try {
            x.open("GET", _url);
            x.send();
        } catch (e) {
            controller.stateLoaded = true;
        }
    }

    function shouldDisableNow() {
        if (!stateLoaded || !isIgnitionRun()) return false;
        if (mode === 0) return false;
        if (mode === 2) return true;
        if (mode === 1) return !startupHandledForCycle;
        if (mode === 3) {
            if (startupHandledForCycle) return false;
            if (lastEnabled) {
                // Desired startup state is ON (already Selected by factory default)
                startupHandledForCycle = true;
                startupPhaseActive = false;
                return false;
            }
            return true;
        }
        return false;
    }

    function evaluateAction() {
        if (!isIgnitionRun()) {
            bootSettleTimer.stop();
            verifyTimer.stop();
            startupPhaseActive = false;
            return;
        }

        if (!shouldDisableNow()) {
            bootSettleTimer.stop();
            verifyTimer.stop();
            return;
        }

        if (isAssSelected() && !pulseInFlight && !bootSettleTimer.running) {
            startupPhaseActive = true;
            dbg("Scheduling disable settle timer (" + settleDelayMs + "ms) for mode=" + mode);
            bootSettleTimer.restart();
        }
    }

    function handlePostReadStatusChange() {
        if (!isIgnitionRun()) return;

        // If A.S.S. turned OFF while we were waiting/retrying, finalize cycle cleanly
        if (!isAssSelected()) {
            retryCount = 0;
            bootSettleTimer.stop();
            verifyTimer.stop();
            if (startupPhaseActive && (mode === 1 || mode === 3)) {
                startupHandledForCycle = true;
                startupPhaseActive = false;
            }
        }

        // In Mode 3 (Remember last state), record explicit user button toggles AFTER startup settle finishes.
        // Ignore IndirectDeselect (Sport mode, defrost, BMS inhibit) so temporary vehicle inhibits never overwrite preference.
        if (mode === 3 && startupHandledForCycle && !startupPhaseActive && !pulseInFlight && !bootSettleTimer.running && !verifyTimer.running) {
            if (isAssSelected() && !lastEnabled) {
                saveRememberedState(true);
            } else if (isAssExplicitlyDeselected() && lastEnabled) {
                saveRememberedState(false);
            }
            return;
        }

        evaluateAction();
    }

    function triggerButtonPulse() {
        if (pulseInFlight) return;
        pulseInFlight = true;
        dbg("Sending AutoStartStopButton_Pressed (hold=" + pulseHoldMs + "ms)");
        AL2HMIBridge.driverAssistSource.autoStartStopButtonPressed(
            AL2HMIBridge.DriverAssistSource.AutoStartStopButton_Pressed
        );
        pulseReleaseTimer.restart();
    }

    Timer {
        id: bootSettleTimer
        interval: controller.settleDelayMs
        repeat: false
        onTriggered: {
            var x = new XMLHttpRequest();
            x.onreadystatechange = function() {
                if (x.readyState !== XMLHttpRequest.DONE) return;
                controller.parseConfig(x.responseText || "");
                if (!controller.isIgnitionRun()) {
                    controller.startupPhaseActive = false;
                    return;
                }
                if (controller.shouldDisableNow() && controller.isAssSelected()) {
                    controller.triggerButtonPulse();
                } else {
                    controller.startupHandledForCycle = true;
                    controller.startupPhaseActive = false;
                }
            };
            try { x.open("GET", controller._url); x.send(); } catch (e) {}
        }
    }

    Timer {
        id: pulseReleaseTimer
        interval: controller.pulseHoldMs
        repeat: false
        onTriggered: {
            AL2HMIBridge.driverAssistSource.autoStartStopButtonPressed(
                AL2HMIBridge.DriverAssistSource.AutoStartStopButton_NotPressed
            );
            controller.pulseInFlight = false;
            controller.dbg("Sent AutoStartStopButton_NotPressed");
            verifyTimer.restart();
        }
    }

    Timer {
        id: verifyTimer
        interval: controller.verifyRetryMs
        repeat: false
        onTriggered: {
            if (!controller.isIgnitionRun()) {
                controller.retryCount = 0;
                controller.startupPhaseActive = false;
                return;
            }
            if (controller.isAssSelected()) {
                if (controller.shouldDisableNow() && controller.retryCount < controller.maxRetries) {
                    controller.retryCount = controller.retryCount + 1;
                    controller.dbg("Verify retry " + controller.retryCount + "/" + controller.maxRetries);
                    controller.triggerButtonPulse();
                } else {
                    controller.dbg("Max retries reached; marking startup cycle handled");
                    controller.retryCount = 0;
                    controller.startupHandledForCycle = true;
                    controller.startupPhaseActive = false;
                }
            } else {
                controller.dbg("Verified A.S.S. is disabled");
                controller.retryCount = 0;
                controller.startupHandledForCycle = true;
                controller.startupPhaseActive = false;
            }
        }
    }

    // Safety unlock for Mode 3: if ignition entered Run and BCM never needed a pulse (e.g. lastEnabled == true),
    // ensure manual toggles are tracked right after settleDelayMs.
    Timer {
        id: rememberReadyTimer
        interval: controller.settleDelayMs + 250
        repeat: false
        onTriggered: {
            if (controller.isIgnitionRun() && controller.mode === 3 && controller.lastEnabled) {
                controller.startupHandledForCycle = true;
                controller.startupPhaseActive = false;
            }
        }
    }

    Connections {
        target: AL2HMIBridge.driverAssistSource
        onAutoStartStopStatusChanged: {
            controller.dbg("autoStartStopStatus changed: " + AL2HMIBridge.driverAssistSource.autoStartStopStatus);
            controller.readStateAndEvaluate(true);
        }
    }

    Connections {
        target: AL2HMIBridge.globalSource
        onVehicleIgnitionStatusChanged: {
            var runNow = controller.isIgnitionRun();
            controller.dbg("vehicleIgnitionStatus changed: Run=" + runNow);
            controller.retryCount = 0;
            bootSettleTimer.stop();
            verifyTimer.stop();
            rememberReadyTimer.stop();

            if (runNow) {
                controller.startupHandledForCycle = false;
                controller.startupPhaseActive = true;
                rememberReadyTimer.restart();
                controller.readStateAndEvaluate(false);
            } else {
                controller.startupHandledForCycle = false;
                controller.startupPhaseActive = false;
            }
        }
    }

    Component.onCompleted: {
        if (isIgnitionRun()) {
            startupHandledForCycle = false;
            startupPhaseActive = true;
            rememberReadyTimer.restart();
        }
        readStateAndEvaluate(false);
    }
}
