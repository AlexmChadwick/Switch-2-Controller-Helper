//  BLEClient.swift
//  Switch 2 Controller Helper
//
//  v7.0 — Minimal approach: ONLY discover Nintendo service.
//
//  v2 of this file received 20-byte input reports successfully.
//  Every version since then broke data flow by adding pairing
//  service interaction, complex state machines, and init writes.
//
//  This version strips back to the bare minimum:
//    1. Connect
//    2. Discover ONLY the Nintendo service
//    3. Subscribe to ALL notify characteristics
//    4. Forward data
//  That's it. No pairing service. No init writes. No phases.

import Foundation
import CoreBluetooth
import os

// MARK: - Discovered Peripheral

struct DiscoveredPeripheral: Identifiable, Sendable {
    let id: UUID
    let name: String
    let rssi: Int
    let advertisedServices: [String]
    let manufacturerHex: String
    let isNintendo: Bool
    let allAdKeys: [String]

    var displayName: String {
        if !name.isEmpty { return name }
        return "(unnamed) \(id.uuidString.prefix(8))…"
    }
}

// MARK: - BLE Client

final class BLEClient: NSObject, Sendable {

    private let bleQueue = DispatchQueue(label: "com.switch2bridge.ble",
                                         qos: .userInteractive)

    nonisolated(unsafe) private var centralManager: CBCentralManager?
    nonisolated(unsafe) private var connectedPeripheral: CBPeripheral?
    nonisolated(unsafe) private var discoveredPeripherals: [UUID: CBPeripheral] = [:]

    // ── Characteristics ──────────────────────────────────────────
    nonisolated(unsafe) private var inputCharacteristic: CBCharacteristic?
    nonisolated(unsafe) private var outputCharacteristic: CBCharacteristic?
    nonisolated(unsafe) private var notifyChars: [CBCharacteristic] = []
    
    nonisolated(unsafe) private var initWriteChar: CBCharacteristic?
    nonisolated(unsafe) private var initCommandsSent: Bool = false

    // ── State ────────────────────────────────────────────────────
    nonisolated(unsafe) private var packetCounter: UInt8 = 0
    nonisolated(unsafe) private var dataReceived: Bool = false
    nonisolated(unsafe) private var inputReportCount: Int = 0
    nonisolated(unsafe) private var notifyConfirmed: Int = 0

    private let logger = Logger(subsystem: "com.switch2bridge.driver",
                                category: "BLE")

    // MARK: Callbacks

    nonisolated(unsafe) var onInputReport: (@Sendable (Data) -> Void)?
    nonisolated(unsafe) var onStatusChange: (@Sendable (ConnectionStatus) -> Void)?
    nonisolated(unsafe) var onPeripheralDiscovered: (@Sendable (DiscoveredPeripheral) -> Void)?
    nonisolated(unsafe) var onLog: (@Sendable (String) -> Void)?

    // MARK: - Public: Lifecycle

    func startScanning() {
        bleQueue.async { [self] in
            discoveredPeripherals.removeAll()
            centralManager = CBCentralManager(delegate: self, queue: bleQueue)
        }
    }

    func stopScanning() {
        bleQueue.async { [self] in
            centralManager?.stopScan()
            if let p = connectedPeripheral {
                centralManager?.cancelPeripheralConnection(p)
            }
            resetState()
            onStatusChange?(.disconnected)
        }
    }

    func connectToPeripheral(id: UUID) {
        bleQueue.async { [self] in
            guard let peripheral = discoveredPeripherals[id] else { return }
            centralManager?.stopScan()
            connectedPeripheral = peripheral
            peripheral.delegate = self
            onStatusChange?(.connecting)
            centralManager?.connect(peripheral, options: [
                CBConnectPeripheralOptionNotifyOnDisconnectionKey: true
            ])
        }
    }

    // MARK: - Public: Output

    func sendRumble(_ rumbleBytes: [UInt8]) {
        bleQueue.async { [self] in
            guard let peripheral = connectedPeripheral,
                  let characteristic = outputCharacteristic else { return }
            var buf = [UInt8](repeating: 0, count: 10)
            buf[0] = BLEConstants.outputRumbleOnly
            buf[1] = packetCounter
            packetCounter = (packetCounter + 1) & 0x0F
            for i in 0..<min(rumbleBytes.count, 8) { buf[2 + i] = rumbleBytes[i] }
            let wt: CBCharacteristicWriteType =
                characteristic.properties.contains(.writeWithoutResponse)
                    ? .withoutResponse : .withResponse
            peripheral.writeValue(Data(buf), for: characteristic, type: wt)
        }
    }

    func sendRaw(_ data: Data) {
        bleQueue.async { [self] in
            guard let p = connectedPeripheral,
                  let c = outputCharacteristic else { return }
            let wt: CBCharacteristicWriteType =
                c.properties.contains(.writeWithoutResponse)
                    ? .withoutResponse : .withResponse
            p.writeValue(data, for: c, type: wt)
        }
    }

    // MARK: - Private: Reset

    private func resetState() {
        connectedPeripheral = nil
        inputCharacteristic = nil
        outputCharacteristic = nil
        initWriteChar = nil
        notifyChars.removeAll()
        discoveredPeripherals.removeAll()
        dataReceived = false
        initCommandsSent = false
        inputReportCount = 0
        notifyConfirmed = 0
    }

    // MARK: - Private: Scanning

    private func beginScan() {
        guard let cm = centralManager, cm.state == .poweredOn else { return }
        onLog?("🔍 Scanning all BLE devices…")
        onStatusChange?(.searching)
        discoveredPeripherals.removeAll()
        cm.scanForPeripherals(
            withServices: nil,
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
        )
    }

    private func shouldAutoConnect(
        name: String,
        advertisementData: [String: Any]
    ) -> (Bool, String) {
        for pattern in BLEConstants.controllerNamePatterns {
            if name.localizedCaseInsensitiveContains(pattern) {
                return (true, "name: \"\(pattern)\"")
            }
        }
        if let mfgData = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data,
           BLEConstants.isNintendoDevice(mfgData) {
            return (true, "Nintendo mfg ID")
        }
        return (false, "")
    }
}

// MARK: - CBCentralManagerDelegate

extension BLEClient: CBCentralManagerDelegate {

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:  beginScan()
        case .poweredOff: onStatusChange?(.error); onLog?("❌ Bluetooth is off")
        case .unauthorized: onStatusChange?(.error); onLog?("❌ Bluetooth permission denied")
        default: onLog?("BT state: \(central.state.rawValue)")
        }
    }

    func centralManager(_ central: CBCentralManager,
                         didDiscover peripheral: CBPeripheral,
                         advertisementData: [String: Any],
                         rssi RSSI: NSNumber) {

        let name = peripheral.name
            ?? advertisementData[CBAdvertisementDataLocalNameKey] as? String
            ?? ""

        let serviceUUIDs = (advertisementData[CBAdvertisementDataServiceUUIDsKey]
            as? [CBUUID])?.map(\.uuidString) ?? []

        let mfgData = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data
        let mfgHex = mfgData?.map { String(format: "%02X", $0) }.joined(separator: " ") ?? ""
        let isNintendo = mfgData.map(BLEConstants.isNintendoDevice) ?? false

        discoveredPeripherals[peripheral.identifier] = peripheral

        let info = DiscoveredPeripheral(
            id: peripheral.identifier,
            name: name,
            rssi: RSSI.intValue,
            advertisedServices: serviceUUIDs,
            manufacturerHex: mfgHex,
            isNintendo: isNintendo,
            allAdKeys: Array(advertisementData.keys)
        )

        if !name.isEmpty || isNintendo {
            onLog?("📡 \"\(name)\" RSSI:\(RSSI) Nintendo:\(isNintendo)")
        }

        onPeripheralDiscovered?(info)

        if connectedPeripheral == nil {
            let (match, reason) = shouldAutoConnect(name: name, advertisementData: advertisementData)
            if match {
                onLog?("🎮 Auto-connecting — \(reason)")
                central.stopScan()
                connectedPeripheral = peripheral
                peripheral.delegate = self
                onStatusChange?(.connecting)
                central.connect(peripheral, options: [
                    CBConnectPeripheralOptionNotifyOnDisconnectionKey: true
                ])
            }
        }
    }

    func centralManager(_ central: CBCentralManager,
                         didConnect peripheral: CBPeripheral) {
        onLog?("✅ Connected to \(peripheral.name ?? "controller")")

        // ╔══════════════════════════════════════════════════════╗
        // ║ KEY DIFFERENCE FROM v3-v6:                          ║
        // ║ Discover ONLY the Nintendo service.                  ║
        // ║ Do NOT discover all services.                        ║
        // ║ Do NOT touch the pairing service.                    ║
        // ║ v2 did exactly this and received input data.         ║
        // ╚══════════════════════════════════════════════════════╝
        onLog?("Discovering Nintendo service ONLY…")
        peripheral.discoverServices([BLEConstants.nintendoServiceUUID])
    }

    func centralManager(_ central: CBCentralManager,
                         didFailToConnect peripheral: CBPeripheral,
                         error: Error?) {
        onLog?("❌ Connect failed: \(error?.localizedDescription ?? "?")")
        onStatusChange?(.error)
        connectedPeripheral = nil
        bleQueue.asyncAfter(deadline: .now() + 2) { [weak self] in self?.beginScan() }
    }

    func centralManager(_ central: CBCentralManager,
                         didDisconnectPeripheral peripheral: CBPeripheral,
                         error: Error?) {
        onLog?("⚠️ Disconnected: \(error?.localizedDescription ?? "clean")")
        resetState()
        onStatusChange?(.disconnected)
        bleQueue.asyncAfter(deadline: .now() + 1) { [weak self] in self?.beginScan() }
    }
}

// MARK: - CBPeripheralDelegate

extension BLEClient: CBPeripheralDelegate {

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        if let error {
            onLog?("❌ Service discovery error: \(error.localizedDescription)")
            return
        }
        guard let services = peripheral.services, !services.isEmpty else {
            onLog?("⚠️ No services found!")
            return
        }
        for svc in services {
            onLog?("Service: \(svc.uuid.uuidString.prefix(8))…")
            peripheral.discoverCharacteristics(nil, for: svc)
        }
    }

    func peripheral(_ peripheral: CBPeripheral,
                     didDiscoverCharacteristicsFor service: CBService,
                     error: Error?) {
        if let error {
            onLog?("❌ Char discovery error: \(error.localizedDescription)")
            return
        }

        guard service.uuid == BLEConstants.nintendoServiceUUID else {
            onLog?("⏭ Skipping non-Nintendo service")
            return
        }

        onLog?("🎮 Nintendo service characteristics:")

        for c in service.characteristics ?? [] {
            let props = describeProperties(c.properties)
            let charShort = String(c.uuid.uuidString.suffix(4))
            onLog?("  🎮 …\(charShort) [\(props)]")

            // ── Subscribe to EVERY notify characteristic ─────────
            if c.properties.contains(.notify) || c.properties.contains(.indicate) {
                notifyChars.append(c)
                onLog?("    → Subscribing to …\(charShort)")
                peripheral.setNotifyValue(true, for: c)
            }

            // ── Track first writable as output ───────────────────
            if c.properties.contains(.write) || c.properties.contains(.writeWithoutResponse) {
                if outputCharacteristic == nil {
                    outputCharacteristic = c
                    onLog?("    → Output candidate: …\(charShort)")
                }
            }

            if c.uuid == BLEConstants.initWriteCharUUID {
                initWriteChar = c
                onLog?("    → Init write char: …\(charShort)")
            }
        }

        onLog?("═══════════════════════════════════════")
        onLog?("📊 Subscribed to \(notifyChars.count) notify characteristics")
        onLog?("   Waiting for notification confirmations…")
        onLog?("═══════════════════════════════════════")

        onStatusChange?(.connected)
    }

    // ── Notification State ───────────────────────────────────

    func peripheral(_ peripheral: CBPeripheral,
                     didUpdateNotificationStateFor characteristic: CBCharacteristic,
                     error: Error?) {
        let charShort = String(characteristic.uuid.uuidString.suffix(4))

        if let error {
            let nsErr = error as NSError
            onLog?("  ❌ Notify FAILED …\(charShort): \(error.localizedDescription)")
            onLog?("     Domain: \(nsErr.domain), Code: \(nsErr.code)")

            if nsErr.domain == CBATTErrorDomain {
                switch nsErr.code {
                case CBATTError.insufficientAuthentication.rawValue:
                    onLog?("  🔐 INSUFFICIENT AUTH — needs BLE bonding")
                case CBATTError.insufficientEncryption.rawValue:
                    onLog?("  🔐 INSUFFICIENT ENCRYPTION — needs BLE bonding")
                default: break
                }
            }
            return
        }

        notifyConfirmed += 1
        onLog?("  🔔 Notify ON [\(notifyConfirmed)/\(notifyChars.count)] …\(charShort)")

        if !initCommandsSent, let writeChar = initWriteChar,
           let p = connectedPeripheral {
            initCommandsSent = true
            onLog?("📤 Sending init commands to F005…")
            p.writeValue(Data(BLEConstants.initCommand1),
                         for: writeChar, type: .withoutResponse)
            bleQueue.asyncAfter(deadline: .now() + 0.1) { [self] in
                p.writeValue(Data(BLEConstants.initCommand2),
                             for: writeChar, type: .withoutResponse)
                onLog?("📤 Init commands sent — motion data should activate")
            }
        }

        if notifyConfirmed == notifyChars.count {
            onLog?("✅ All \(notifyConfirmed) notifications confirmed!")
            onLog?("   Waiting for input data…")
        }
    }

    // ── Value Updates (Notifications) ────────────────────────

    func peripheral(_ peripheral: CBPeripheral,
                     didUpdateValueFor characteristic: CBCharacteristic,
                     error: Error?) {
        let charShort = String(characteristic.uuid.uuidString.suffix(4))

        if let error {
            let nsErr = error as NSError
            onLog?("  ❌ Value error …\(charShort): \(error.localizedDescription)")
            onLog?("     Domain: \(nsErr.domain), Code: \(nsErr.code)")
            return
        }

        guard let data = characteristic.value, !data.isEmpty else {
            onLog?("  📭 …\(charShort): empty")
            return
        }

        inputReportCount += 1

        let hex = data.prefix(32).map { String(format: "%02X", $0) }.joined(separator: " ")
        let suffix = data.count > 32 ? "… (\(data.count)B)" : " (\(data.count)B)"

        if !dataReceived {
            dataReceived = true
            inputCharacteristic = characteristic
            onLog?("═══════════════════════════════════════")
            onLog?("🎉 FIRST INPUT DATA!")
            onLog?("   Char: \(characteristic.uuid.uuidString)")
            onLog?("   Size: \(data.count) bytes")
            onLog?("   Data: \(hex)\(suffix)")
            onLog?("═══════════════════════════════════════")
        }

        // Log first 30 reports, then every 200th
        if inputReportCount <= 30 || inputReportCount % 200 == 0 {
            onLog?("📦 …\(charShort) #\(inputReportCount): \(hex)\(suffix)")
        }

        onInputReport?(data)
    }

    // ── Helpers ──────────────────────────────────────────────

    private func describeProperties(_ p: CBCharacteristicProperties) -> String {
        var parts: [String] = []
        if p.contains(.read)                 { parts.append("R") }
        if p.contains(.write)                { parts.append("W") }
        if p.contains(.writeWithoutResponse) { parts.append("WnR") }
        if p.contains(.notify)               { parts.append("N") }
        if p.contains(.indicate)             { parts.append("I") }
        return parts.joined(separator: ",")
    }
}
