# BLE discovery investigation — vívoactive 5 / Radiacode 103

Status: reproducible on real hardware, 2026-10-18. **No direct Radiacode connection achieved.** The app still displays simulated radiation readings.

## Hardware and observations

- Garmin vívoactive 5, Connect IQ watch app from `test/ble-diagnostics`; scan interval 15 s.
- Radiacode 103 (advertised name `RadiaCode-103`, observed BLE address `52:43:06:70:0F:F5` in earlier captures).
- ESP32-CAM (AI Thinker) using Arduino ESP32 BLE library as a controlled advertiser.
- nRF52840 USB dongle with Wireshark BLE sniffer for independent packet capture.

In the Garmin diagnostics, `P` counts observed scan entries; `N` counts distinct non-null advertised names. `CB 1/0` means scan-state callback 1 with success status 0, and `CB 0/0` is the successful stop callback. These state callbacks **do not themselves imply received advertisements**.

| BLE transmitter / configuration | Watch result |
|---|---|
| Radiacode 103, iPhone Bluetooth disabled during scan | `P0 N0`; `CB 1/0` then `CB 0/0` |
| ESP32-CAM, initial SDK-generated advertising with 128-bit service UUID | `P126` |
| ESP32-CAM, same sketch but `addServiceUUID` commented out | `P140 N1` |
| ESP32-CAM, explicit advertising data with name and no flags or UUID | `P0 N0` |
| Same explicit advertising, `advData.setFlags(0x06)` | `P139 N1` |
| Same explicit advertising, `advData.setFlags(0x04)` | `P0 N0` |
| Same explicit advertising, `advData.setFlags(0x05)` | `P136 N1` |

Flag bits:
- `0x01`: LE Limited Discoverable Mode
- `0x02`: LE General Discoverable Mode
- `0x04`: BR/EDR Not Supported

**Interpretation:** With the controlled ESP32 transmitter, Garmin scan results appeared when either discoverable bit was set (`0x05`, `0x06`) and disappeared when neither was set (absent or `0x04`). A service UUID was not required. This strongly suggests a discoverability-based filtering condition somewhere in the real-device BLE scan path. It is not proof of the internal firmware implementation and should not be described as a guaranteed Garmin API contract.

Earlier Radiacode sniffing suggests that the normal ADV payload carries its device name rather than discoverable Flags; a corresponding Scan Response carried other data. **Recheck actual Radiacode ADV/SCAN_RSP bytes against a saved capture before treating this as definitive.** The ESP32 experiment did not distinguish empty scan-response behavior from every Radiacode-specific behavior, but changing just flags between its final variants isolated the flags' effect for that transmitter.

## Primary SDK documentation

- [Garmin Toybox.BluetoothLowEnergy](https://developer.garmin.com/connect-iq/api-docs/Toybox/BluetoothLowEnergy.html): `setScanState`, `onScanResults`, `pairDevice(scanResult)`, `getPairedDevices()`, `getBondedDevices()`, `registerProfile()`.
- [ScanResult](https://developer.garmin.com/connect-iq/api-docs/Toybox/BluetoothLowEnergy/ScanResult.html): returned from scanning, cannot be constructed by an app; includes `hasAddress()`.
- [Device](https://developer.garmin.com/connect-iq/api-docs/Toybox/BluetoothLowEnergy/Device.html): get devices through pairing or system-paired list.
- [Garmin Developer Forum: Connect IQ BLE scan issue](https://forums.garmin.com/developer/connect-iq/i/bug-reports/connect-iq-ble-scan-issue): analogous missing results when a discoverable flag was absent, and Garmin response acknowledging an investigation ticket.

## Supported pairing routes / next steps

`BluetoothLowEnergy.pairDevice()` **requires a real `ScanResult`**, so the captured device MAC cannot simply be supplied to directly connect. `ScanResult.hasAddress()` filters an already-received result and is not a way to generate one. Registering a profile exposes the UUIDs/characteristics for later GATT access; it is not documented as an override to discovery filtering.

`getPairedDevices()` and `getBondedDevices()` are worth evaluating only if the Radiacode was genuinely paired/bonded with the Garmin system and accessible to the Connect IQ app. This has not been established. There is no documented connect-by-MAC or raw scan-flags override in the checked public API.

**Next non-proxy experiment:** verify the Radiacode ADV/SCAN_RSP bytes once more; investigate whether it can intentionally advertise discoverability under any supported device mode. If impossible, direct Connect IQ access is blocked at discovery on the tested watch/firmware. An intermediary BLE advertiser would remain an option, but is not yet part of this branch.

## Follow-up test: GATT profile registration before scanning (2026-12-23)

Firmware 4.15 on the user's Radiacode 103 did not change the original
scan-only behavior on vivoactive5: while scanning `P0 N0 CB 1/0`, after
15 seconds `P0 N0 CB 0/0`. These are **pre-change** baseline measurements.

The experimental branch now registers the Radiacode GATT service
`e63215e5-7003-49d8-96b0-b024798fb901`, write characteristic
`e63215e6-7003-49d8-96b0-b024798fb901`, and notify characteristic
`e63215e7-7003-49d8-96b0-b024798fb901` with its CCCD before starting the
15-second scan. The registration callback status is logged as
`BLE onProfileRegister status=...`. The test still **does not pair or
connect** and both displayed measurements remain synthetic.

Test procedure: pull `test/ble-diagnostics`, rebuild for `vivoactive5`,
transfer the new PRG, disconnect the Radiacode from phone/desktop clients,
start the app and record the `REG/SCAN/STOP`, `P`, `N` and `CB` values.
A profile-registration failure is marked `PROFILE ERROR <status>` and
prevents scanning; this is a distinct result from `P0 N0`.

Rationale: [ololobus/rad_monitor_ciq](https://github.com/ololobus/rad_monitor_ciq)
reports an actual Garmin Instinct 3 Solar + Radiacode 102 BLE connection using
profile-registration-first, but that does not prove a vivoactive5/Radiacode 103
scan fix. This is a controlled comparison only.

## ScanResult persistence experiment (v0.3.4, 2026-12-23)

Garmin documents `Application.Storage.setValue()` support for native
`BluetoothLowEnergy.ScanResult` objects (Connect IQ 3.2+). This is **not**
raw serialization that allows modifying BLE MAC addresses. The ScanResult
class cannot be instantiated; `getRawData()` returns advertisement payload,
not the native connection handle or an editable address.

The watch screen now shows `CACHE: EMPTY/SAVED/RESTORED/ERROR`,
`MAC MATCH: YES/NO/UNKNOWN` against the known Radiacode BLE address
`52:43:06:70:0F:F5`, and `RAW AD: <n> bytes`.
The first received scan result is stored once and reloaded on the next
app launch. It does **not** pair, connect, inject an address or modify the
result. `P0 N0` means there is no result available to save; a different
visible BLE peripheral is required for testing persistence. Do not interpret
`MAC MATCH: NO` as proof that an address-rewrite approach works.

This change is source-level only; it has not yet been compiled/tested on
actual Garmin hardware. Some Connect IQ compiler versions have reported
static type-checking issues for ScanResult Storage values (even though the
runtime API supports them); report the exact compiler output if encountered.


## Firmware 4.15 independent on-air capture (2026-12-24)

**Evidence:** locally captured Nordic nRF52840/Wireshark file
`koppelung_6.pcapng` (not committed; contains surrounding BLE traffic).
This section was checked against the actual PCAPNG Enhanced Packet Blocks,
not inferred from watch UI or earlier summaries.

- Radiacode 103 firmware **4.15**, advertised BLE address
  `52:43:06:70:0F:F5`.
- Garmin vívoactive 5 software **17.54**, DFU display `38f864`;
  Connect IQ diagnostic app **v0.3.5 BLE-LOG**.
- Capture has **5,591 packets** in total. **224** captured BLE frames
  contain the known Radiacode address.
- All **224** matching frames have BLE advertising PDU type **ADV_IND**
  (PDU type 0) and payload length **35 bytes**: 6 bytes AdvA +
  **29 bytes advertising data**. This PDU type is connectable and
  undirected; it does not itself guarantee that the host reports it
  as discoverable to an app.
- **223/224** matching frames contain exactly this 29-byte advertising
  data field:
  `1C 09 52 61 64 69 61 43 6F 64 65 2D 31 30 33 23 52 43 2D 31 30 33 2D 30 30 34 30 38 35`
  = AD length `0x1C`, AD type `0x09` (Complete Local Name), text
  `RadiaCode-103#RC-103-004085`.
- **1/224** contains a different/corrupted 29-byte data field after
  `1C 09`; do not treat it as a valid alternative advertisement.
- None of the 224 recorded matching AdvData fields contain an AD
  type `0x01` Flags field. No Radiacode SCAN_RSP was identified in
  the matching-address frames.
- The full-name AD structure is **29 bytes**.
  Adding the usual three-byte Flags structure `02 01 06`
  would require **32 bytes**, exceeding the **31-byte** legacy
  advertising data limit. Possible *vendor-side* alternatives include
  shortening the advertised name or distributing name and Flags across
  advertisement/scan response. This packet-size observation does **not**
  prove why Radiacode chose the current layout.

### Comparison against Garmin on-device logs

When the same detector is on and disconnected from the iPhone app,
Garmin's GATT profile registers successfully:

```text
BLE onProfileRegister status=0
BLE SCAN START after profile registration
BLE onScanStateChange state=1 status=0
BLE SCAN STOP totalResults=0 namedDevices=0
BLE onScanStateChange state=0 status=0
```

This output was reproduced in **two full 15-second scans** on the
vívoactive 5. The instrumented `onScanResults()` callback never logged
an invocation, so the watch application did not merely reject the
Radiacode because of its name or GATT UUID.

The October 2026 ESP32-CAM controlled advertising tests documented above
provide supporting evidence: flags `0x05` and `0x06` were visible on
this Garmin, whereas missing Flags and `0x04` were not visible.
The captured Radiacode payload is consistent with that behavior, but
a causal Garmin firmware filter is **not proven** just by the capture.

### Vendor request and scope

Ask Radiacode support to confirm whether the Radiacode 103 BLE
advertising under firmware 4.15 can be configured or updated to include
LE General Discoverable Mode (typically Flags AD type `0x01`, value
`0x06` when BR/EDR is unsupported), ideally without breaking existing
phone compatibility. If a beta or configuration option exists, offer to
test it with the Garmin vívoactive 5. Ask whether advertising differs
between Radiacode 102 and 103.

No firmware changes or unsafe workarounds were made. Our app's visible
dose values, where present, are **synthetic**, and no live BLE connection
to the Radiacode 103 has been achieved.

Reference third-party implementation:
[RadMonitor](https://github.com/ololobus/rad_monitor_ciq) reports a
working direct Garmin Instinct 3 Solar + Radiacode 102 (firmware 4.14)
connection; this is a different watch/detector pair and cannot establish
that the present capture should be discoverable on vívoactive 5.
