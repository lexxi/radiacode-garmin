import Toybox.BluetoothLowEnergy;
import Toybox.System;
import Toybox.WatchUi;

// Scan-only diagnostic. Does not connect, pair or read measurements.
class RadiacodeBleDelegate extends BluetoothLowEnergy.BleDelegate {
    var _view;

    function initialize(view) {
        BleDelegate.initialize();
        _view = view;
    }

    function onProfileRegister(uuid, status) {
        _view.onBleProfileRegister(status);
    }

    function onScanResults(results) {
        System.println("BLE onScanResults callback");
        var count = 0;
        var entry = results.next();
        while (entry != null) {
            var scanResult = entry as BluetoothLowEnergy.ScanResult;
            count += 1;
            _view.onBleAdvertisement();

            // Log each result even if unnamed or already cached.
            var name = scanResult.getDeviceName();
            var nameText = name == null ? "(unnamed)" : name;
            try {
                var raw = scanResult.getRawData();
                var rawBytes = raw == null ? 0 : raw.size();
                var target = scanResult.hasAddress("52:43:06:70:0F:F5");
                System.println("BLE result name=" + nameText +
                    " rawBytes=" + rawBytes +
                    " targetMAC=" + target +
                    " RSSI=" + scanResult.getRssi());
            } catch (e) {
                System.println("BLE result diagnostic error: " + e);
            }

            _view.onBleScanResult(scanResult);
            if (name != null) {
                _view.onBleDevice(name);
            }
            entry = results.next();
        }
        System.println("BLE onScanResults count=" + count);
    }

    function onScanStateChange(state, status) {
        _view.onBleScanState(state, status);
        if (status != BluetoothLowEnergy.STATUS_SUCCESS) {
            _view.setBleStatus("BLE SCAN ERROR");
        }
    }
}
