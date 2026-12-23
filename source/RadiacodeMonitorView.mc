import Toybox.Graphics;
import Toybox.BluetoothLowEnergy;
import Toybox.System;
import Toybox.Timer;
import Toybox.WatchUi;

class RadiacodeMonitorView extends WatchUi.View {

    // DEMO only: no connection to a real Radiacode device.
    // Update this identifier whenever the diagnostic build changes.
    const DIAGNOSTIC_VERSION = "v0.3.2 BLE-REG";
    var _timer;
    var _bleDelegate;
    var _bleStatus = "BLE: NOT STARTED";
    var _scanCallback = "CB: NONE";
    var _deviceCount = 0;
    var _advertisementCount = 0;
    var _knownNames = [];
    var _seconds = 0;
    var _scanStopped = false;
    var _scanStarted = false;
    var _profileRegistered = false;
    var _profilePending = false;
    var _viewActive = false;
    var _doseRate = 0.124;
    var _dose = 0.0;

    function initialize() {
        View.initialize();
        _timer = new Timer.Timer();
    }

    function onShow() {
        _viewActive = true;
        // One simulated sample per second while the view is visible.
        _timer.start(method(:onSample), 1000, true);
        startBleScan();
    }

    function onHide() {
        _viewActive = false;
        _timer.stop();
        try {
            BluetoothLowEnergy.setScanState(BluetoothLowEnergy.SCAN_STATE_OFF);
        } catch (e) {
            System.println("BLE stop: " + e);
        }
    }

    function onBleScanState(state, status) {
        _scanCallback = "CB " + state.toString() + "/" + status.toString();
        System.println("BLE onScanStateChange state=" + state + " status=" + status);
        WatchUi.requestUpdate();
    }

    function setBleStatus(status) {
        _bleStatus = status;
        WatchUi.requestUpdate();
    }

    function onBleAdvertisement() {
        _advertisementCount += 1;
        WatchUi.requestUpdate();
    }

    function onBleDevice(name) {
        // Count unique advertised names; unnamed advertisements are ignored.
        if (_knownNames.indexOf(name) == -1) {
            _knownNames.add(name);
            _deviceCount += 1;
            System.println("BLE found: " + name);
        }
        if (name.toLower().find("radiacode") != null) {
            _bleStatus = "RADIACODE FOUND";
        } else if (_bleStatus != "RADIACODE FOUND") {
            _bleStatus = "BLE DEVICES: " + _deviceCount;
        }
        WatchUi.requestUpdate();
    }

    function startBleScan() {
        _knownNames = [];
        _deviceCount = 0;
        _advertisementCount = 0;
        _seconds = 0;
        _scanStopped = false;
        _scanStarted = false;
        _bleStatus = "BLE: REGISTERING";
        _scanCallback = "CB: NONE";
        try {
            _bleDelegate = new RadiacodeBleDelegate(self);
            BluetoothLowEnergy.setDelegate(_bleDelegate);
            if (_profileRegistered) {
                startScanAfterRegistration();
            } else if (!_profilePending) {
                _profilePending = true;
                BluetoothLowEnergy.registerProfile({
                    :uuid => BluetoothLowEnergy.stringToUuid("e63215e5-7003-49d8-96b0-b024798fb901"),
                    :characteristics => [
                        { :uuid => BluetoothLowEnergy.stringToUuid("e63215e6-7003-49d8-96b0-b024798fb901"), :descriptors => [] },
                        { :uuid => BluetoothLowEnergy.stringToUuid("e63215e7-7003-49d8-96b0-b024798fb901"), :descriptors => [BluetoothLowEnergy.cccdUuid()] }
                    ]
                });
            }
        } catch (e) {
            _profilePending = false;
            _bleStatus = "BLE START ERROR";
            System.println("BLE setup failed: " + e);
        }
        WatchUi.requestUpdate();
    }

    function onBleProfileRegister(status) {
        _profilePending = false;
        System.println("BLE onProfileRegister status=" + status);
        if (status != BluetoothLowEnergy.STATUS_SUCCESS) {
            _bleStatus = "PROFILE ERROR " + status;
            _scanStopped = true;
            WatchUi.requestUpdate();
            return;
        }
        _profileRegistered = true;
        if (_viewActive) {
            startScanAfterRegistration();
        }
    }

    function startScanAfterRegistration() {
        try {
            _seconds = 0;
            _scanStarted = true;
            _bleStatus = "BLE: SCANNING";
            BluetoothLowEnergy.setScanState(BluetoothLowEnergy.SCAN_STATE_SCANNING);
            System.println("BLE scan started after profile registration");
        } catch (e) {
            _scanStarted = false;
            _bleStatus = "BLE SCAN ERROR";
            System.println("BLE scan failed: " + e);
        }
        WatchUi.requestUpdate();
    }

    function stopBleScan() {
        // Set a visible result before calling BLE: even an API error
        // must not leave the screen stuck on "SCANNING".
        _scanStopped = true;
        _scanStarted = false;
        if (_bleStatus == "BLE: SCANNING") {
            _bleStatus = "BLE: NO NAMED DEV";
        }
        try {
            BluetoothLowEnergy.setScanState(BluetoothLowEnergy.SCAN_STATE_OFF);
        } catch (e) {
            _bleStatus = "BLE STOP ERROR";
            System.println("BLE scan stop failed: " + e);
        }
        WatchUi.requestUpdate();
    }

    function onSample() {
        _seconds += 1;
        // Use the already working 1-second simulation timer to end BLE scanning.
        if (_scanStarted && _seconds >= 15 && !_scanStopped) {
            stopBleScan();
        }

        // Deterministic test pattern: 0.104 ... 0.144 µSv/h.
        // A non-random pattern makes simulator testing reproducible.
        _doseRate = 0.104 + ((_seconds % 5) * 0.010);

        // Dose in µSv = dose rate in µSv/h multiplied by 1/3600 h.
        // This is a demo estimate, not a reading from Radiacode.
        _dose += _doseRate / 3600.0;

        WatchUi.requestUpdate();
    }

    function onUpdate(dc) {
        var w = dc.getWidth();
        var h = dc.getHeight();
        var x = w / 2;

        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
        dc.clear();

        // BLE diagnostic above the existing measurement layout.
        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(
            x, h * 6 / 100,
            Graphics.FONT_XTINY,
            (_scanStopped ? "STOP " : (_scanStarted ? "SCAN " : "REG ")) + _seconds.toString() + "s " +
            "P" + _advertisementCount.toString() + " N" + _deviceCount.toString() +
            (_bleStatus == "RADIACODE FOUND" ? " RAD" : ""),
            Graphics.TEXT_JUSTIFY_CENTER
        );

        dc.drawText(x, h * 10 / 100, Graphics.FONT_XTINY,
            _scanCallback, Graphics.TEXT_JUSTIFY_CENTER);

        // Always show the installed diagnostic build, also during BLE scanning.
        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, h * 92 / 100, Graphics.FONT_XTINY,
            DIAGNOSTIC_VERSION, Graphics.TEXT_JUSTIFY_CENTER);

        // DOSISLEISTUNG (unchanged layout)
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(
            x, h * 16 / 100,
            Graphics.FONT_SMALL,
            "DOSISLEISTUNG",
            Graphics.TEXT_JUSTIFY_CENTER
        );

        dc.setColor(Graphics.COLOR_GREEN, Graphics.COLOR_TRANSPARENT);
        dc.drawText(
            x + 35, h * 33 / 100,
            Graphics.FONT_NUMBER_MEDIUM,
            _doseRate.format("%.3f"),
            Graphics.TEXT_JUSTIFY_RIGHT
        );
        dc.drawText(
            x + 40, h * 39 / 100,
            Graphics.FONT_SMALL,
            "\u00B5Sv/h",
            Graphics.TEXT_JUSTIFY_LEFT
        );

        // DOSIS (unchanged layout)
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(
            x, h * 59 / 100,
            Graphics.FONT_SMALL,
            "DOSIS",
            Graphics.TEXT_JUSTIFY_CENTER
        );

        dc.drawText(
            x + 20, h * 74 / 100,
            Graphics.FONT_LARGE,
            _dose.format("%.4f"),
            Graphics.TEXT_JUSTIFY_RIGHT
        );
        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(
            x + 25, h * 77 / 100,
            Graphics.FONT_SMALL,
            "\u00B5Sv",
            Graphics.TEXT_JUSTIFY_LEFT
        );
    }
}
