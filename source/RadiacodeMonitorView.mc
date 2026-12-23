import Toybox.Application.Storage;
import Toybox.Graphics;
import Toybox.BluetoothLowEnergy;
import Toybox.System;
import Toybox.Timer;
import Toybox.WatchUi;

class RadiacodeMonitorView extends WatchUi.View {

    // DEMO only: no connection to a real Radiacode device.
    // Update this identifier whenever the diagnostic build changes.
    const DIAGNOSTIC_VERSION = "v0.3.5 BLE-LOG";
    const TARGET_ADDRESS = "52:43:06:70:0F:F5";
    const CACHE_KEY = "ble_diag_scanresult";
    var _timer;
    var _bleDelegate;
    var _bleStatus = "BLE: NOT STARTED";
    var _scanCallback = "CB: NONE";
    var _profileStatus = "NOT STARTED";
    var _cacheStatus = "EMPTY";
    var _cacheAddress = "UNKNOWN";
    var _cacheRawBytes = -1;
    var _cacheScanResult = null;
    var _scanSeconds = 0;
    var _deviceCount = 0;
    var _advertisementCount = 0;
    var _knownNames = [];
    var _seconds = 0;
    var _scanStopped = false;
    var _scanStarted = false;
    var _profileRegistered = false;
    var _profilePending = false;
    var _viewActive = false;
    var _dose = 0.0;

    function initialize() {
        View.initialize();
        _timer = new Timer.Timer();
    }

    function onShow() {
        _viewActive = true;
        loadCachedScanResult();
        // Scan timeout plus explicitly labeled synthetic demo dose.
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

    // The ScanResult is a Garmin-owned object. Its BLE address cannot be edited.
    function loadCachedScanResult() {
        _cacheScanResult = null;
        _cacheStatus = "EMPTY";
        _cacheAddress = "UNKNOWN";
        _cacheRawBytes = -1;
        try {
            var cached = Storage.getValue(CACHE_KEY);
            if (cached != null) {
                _cacheScanResult = cached as BluetoothLowEnergy.ScanResult;
                _cacheStatus = "RESTORED";
                describeCachedScanResult();
                System.println("BLE cache restored");
            }
        } catch (e) {
            _cacheStatus = "LOAD ERROR";
            System.println("BLE cache load failed: " + e);
        }
        WatchUi.requestUpdate();
    }

    function describeCachedScanResult() {
        if (_cacheScanResult == null) { return; }
        try {
            _cacheAddress = _cacheScanResult.hasAddress(TARGET_ADDRESS) ? "YES" : "NO";
            var raw = _cacheScanResult.getRawData();
            _cacheRawBytes = raw == null ? 0 : raw.size();
        } catch (e) {
            _cacheStatus = "READ ERROR";
            System.println("BLE cache inspection failed: " + e);
        }
    }

    function onBleScanResult(result) {
        // Preserve the first visible device for a restart test, but do not pair.
        if (_cacheScanResult != null) { return; }
        try {
            Storage.setValue(CACHE_KEY, result);
            _cacheScanResult = Storage.getValue(CACHE_KEY) as BluetoothLowEnergy.ScanResult;
            _cacheStatus = _cacheScanResult == null ? "SAVE FAILED" : "SAVED";
            describeCachedScanResult();
            System.println("BLE cache saved; target=" + _cacheAddress +
                ", raw AD bytes=" + _cacheRawBytes);
        } catch (e) {
            _cacheStatus = "SAVE ERROR";
            System.println("BLE cache save failed: " + e);
        }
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
        _scanSeconds = 0;
        _scanStopped = false;
        _scanStarted = false;
        _bleStatus = "REGISTERING";
        _profileStatus = _profileRegistered ? "OK (CACHED)" : "PENDING";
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
            _profileStatus = "START ERROR";
            _bleStatus = "START ERROR";
            System.println("BLE setup failed: " + e);
        }
        WatchUi.requestUpdate();
    }

    function onBleProfileRegister(status) {
        _profilePending = false;
        _profileStatus = (status == BluetoothLowEnergy.STATUS_SUCCESS ? "OK " : "ERR ") + status.toString();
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
            _scanSeconds = 0;
            _scanStarted = true;
            _bleStatus = "BLE: SCANNING";
            BluetoothLowEnergy.setScanState(BluetoothLowEnergy.SCAN_STATE_SCANNING);
            System.println("BLE SCAN START after profile registration");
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
        System.println("BLE SCAN STOP totalResults=" + _advertisementCount +
            " namedDevices=" + _deviceCount);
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
        if (_scanStarted && !_scanStopped) {
            _scanSeconds += 1;
            if (_scanSeconds >= 15) {
                stopBleScan();
            }
        }

        // Synthetic demo only; never claim this is a physical measurement.
        _dose += 0.124 / 3600.0;

        WatchUi.requestUpdate();
    }

    function onUpdate(dc) {
        var w = dc.getWidth();
        var h = dc.getHeight();
        var x = w / 2;

        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
        dc.clear();

        // Diagnostic-first layout: all BLE state visible without obscuring it
        // with invented live radiation measurements.
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, h * 7 / 100, Graphics.FONT_SMALL,
            "RADIACODE BLE", Graphics.TEXT_JUSTIFY_CENTER);

        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, h * 18 / 100, Graphics.FONT_XTINY,
            "PROFILE: " + _profileStatus, Graphics.TEXT_JUSTIFY_CENTER);

        dc.drawText(x, h * 29 / 100, Graphics.FONT_XTINY,
            "STATE: " + (_scanStopped ? "STOP" : (_scanStarted ? "SCAN" : "REG")) +
            " " + _scanSeconds.toString() + "s", Graphics.TEXT_JUSTIFY_CENTER);

        dc.drawText(x, h * 40 / 100, Graphics.FONT_XTINY,
            "P " + _advertisementCount.toString() +
            "    N " + _deviceCount.toString(),
            Graphics.TEXT_JUSTIFY_CENTER);

        dc.drawText(x, h * 51 / 100, Graphics.FONT_XTINY,
            _scanCallback, Graphics.TEXT_JUSTIFY_CENTER);

        dc.drawText(x, h * 60 / 100, Graphics.FONT_XTINY,
            "CACHE: " + _cacheStatus, Graphics.TEXT_JUSTIFY_CENTER);

        dc.drawText(x, h * 70 / 100, Graphics.FONT_XTINY,
            "MAC MATCH: " + _cacheAddress, Graphics.TEXT_JUSTIFY_CENTER);

        dc.drawText(x, h * 80 / 100, Graphics.FONT_XTINY,
            "RAW AD: " + (_cacheRawBytes < 0 ? "-" : _cacheRawBytes.toString()) + " bytes",
            Graphics.TEXT_JUSTIFY_CENTER);

        dc.drawText(x, h * 90 / 100, Graphics.FONT_XTINY,
            DIAGNOSTIC_VERSION, Graphics.TEXT_JUSTIFY_CENTER);
    }
}
