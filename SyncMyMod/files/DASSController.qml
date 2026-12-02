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

    property bool eliminatorEnabled: false
    property bool stateLoaded: false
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

    function isAssActiveOn() {
        return AL2HMIBridge.driverAssistSource.autoStartStopStatus === AL2HMIBridge.DriverAssistSource.AutoStartStopStatus_Selected;
    }

    function readStateAndEvaluate() {
        var mySeq = ++readSeq;
        var x = new XMLHttpRequest();
        x.onreadystatechange = function() {
            if (x.readyState !== XMLHttpRequest.DONE) return;
            if (mySeq !== controller.readSeq) return;
            controller.eliminatorEnabled = /"enabled"\s*:\s*true/.test(x.responseText || "");
            controller.stateLoaded = true;
            controller.dbg("Loaded switch.json: eliminatorEnabled=" + controller.eliminatorEnabled);
            controller.evaluateAutoDisable();
        };
        try {
            x.open("GET", _url);
            x.send();
        } catch (e) {
            controller.stateLoaded = true;
        }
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

    function evaluateAutoDisable() {
        if (!stateLoaded || !eliminatorEnabled) {
            bootSettleTimer.stop();
            verifyTimer.stop();
            return;
        }
        if (isIgnitionRun() && isAssActiveOn() && !pulseInFlight && !bootSettleTimer.running) {
            dbg("Detected Run + A.S.S. Selected; starting settle timer (" + settleDelayMs + "ms)");
            bootSettleTimer.restart();
        }
    }

    Timer {
        id: bootSettleTimer
        interval: controller.settleDelayMs
        repeat: false
        onTriggered: {
            // Re-read switch.json right before firing in case user toggled OFF during settle window
            var x = new XMLHttpRequest();
            x.onreadystatechange = function() {
                if (x.readyState !== XMLHttpRequest.DONE) return;
                controller.eliminatorEnabled = /"enabled"\s*:\s*true/.test(x.responseText || "");
                if (controller.eliminatorEnabled && controller.isIgnitionRun() && controller.isAssActiveOn()) {
                    controller.triggerButtonPulse();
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
            if (controller.eliminatorEnabled) {
                verifyTimer.restart();
            }
        }
    }

    Timer {
        id: verifyTimer
        interval: controller.verifyRetryMs
        repeat: false
        onTriggered: {
            if (!controller.eliminatorEnabled || !controller.isIgnitionRun()) {
                controller.retryCount = 0;
                return;
            }
            if (controller.isAssActiveOn()) {
                if (controller.retryCount < controller.maxRetries) {
                    controller.retryCount = controller.retryCount + 1;
                    controller.dbg("Verify retry " + controller.retryCount + "/" + controller.maxRetries);
                    controller.triggerButtonPulse();
                } else {
                    controller.dbg("Max retries reached; stopping attempts until next transition");
                }
            } else {
                controller.dbg("Verified A.S.S. is no longer Selected");
                controller.retryCount = 0;
            }
        }
    }

    Connections {
        target: AL2HMIBridge.driverAssistSource
        onAutoStartStopStatusChanged: {
            controller.dbg("autoStartStopStatus changed: " + AL2HMIBridge.driverAssistSource.autoStartStopStatus);
            if (!controller.isAssActiveOn()) {
                controller.retryCount = 0;
                bootSettleTimer.stop();
                verifyTimer.stop();
            }
            controller.readStateAndEvaluate();
        }
    }

    Connections {
        target: AL2HMIBridge.globalSource
        onVehicleIgnitionStatusChanged: {
            controller.dbg("vehicleIgnitionStatus changed: " + AL2HMIBridge.globalSource.vehicleIgnitionStatus);
            controller.retryCount = 0;
            controller.readStateAndEvaluate();
        }
    }

    Component.onCompleted: {
        readStateAndEvaluate();
    }
}
