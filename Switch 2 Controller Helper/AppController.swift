//  AppController.swift
//  Switch 2 Controller Helper

import Foundation
import Observation
import os

enum ConnectionStatus: String, Sendable {
    case disconnected = "Disconnected"
    case searching    = "Searching…"
    case connecting   = "Connecting…"
    case connected    = "Connected"
    case error        = "Error"
}

@MainActor
@Observable
final class AppController {

    var connectionStatus: ConnectionStatus = .disconnected
    var isVirtualHIDEnabled: Bool = true {
        didSet { UserDefaults.standard.set(isVirtualHIDEnabled, forKey: "isVirtualHIDEnabled") }
    }
    var isRumbleEnabled: Bool = true {
        didSet { UserDefaults.standard.set(isRumbleEnabled, forKey: "isRumbleEnabled") }
    }
    var virtualHIDActive: Bool = false
    var batteryLevel: Int? = nil
    var errorMessage: String? = nil
    var logMessages: [String] = []
    var discoveredDevices: [DiscoveredPeripheral] = []

    /// Count of raw input reports received (for debugging).
    var inputReportCount: Int = 0

    var menuBarIcon: String {
        switch connectionStatus {
        case .connected:               return "gamecontroller.fill"
        case .searching, .connecting:  return "gamecontroller"
        case .error:                   return "exclamationmark.triangle"
        case .disconnected:            return "gamecontroller"
        }
    }

    private let logger = Logger(subsystem: "com.switch2bridge.driver", category: "Controller")
    private var bleClient: BLEClient?
    private let virtualGamepad = VirtualGamepad()
    private let keyboardBridge = KeyboardBridge()

    init() {
        UserDefaults.standard.register(defaults: [
            "isVirtualHIDEnabled": true,
            "isRumbleEnabled": true
        ])
        isVirtualHIDEnabled = UserDefaults.standard.bool(forKey: "isVirtualHIDEnabled")
        isRumbleEnabled     = UserDefaults.standard.bool(forKey: "isRumbleEnabled")
    }

    func connect() {
        guard connectionStatus == .disconnected || connectionStatus == .error else { return }
        discoveredDevices.removeAll()
        inputReportCount = 0

        let client = BLEClient()
        self.bleClient = client

        // ── Log callback ─────────────────────────────────────────
        client.onLog = { [weak self] message in
            Task { @MainActor [weak self] in self?.log(message) }
        }

        // ── Device discovery ─────────────────────────────────────
        client.onPeripheralDiscovered = { [weak self] info in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let idx = self.discoveredDevices.firstIndex(where: { $0.id == info.id }) {
                    self.discoveredDevices[idx] = info
                } else {
                    self.discoveredDevices.append(info)
                }
                self.discoveredDevices.sort { a, b in
                    if a.isNintendo != b.isNintendo { return a.isNintendo }
                    if a.name.isEmpty != b.name.isEmpty { return !a.name.isEmpty }
                    return a.rssi > b.rssi
                }
            }
        }

        // ── Status ───────────────────────────────────────────────
        client.onStatusChange = { [weak self] status in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.connectionStatus = status
                self.log("Status: \(status.rawValue)")
                switch status {
                case .connected:
                    // Try Virtual HID but don't let failure affect BLE
                    if self.isVirtualHIDEnabled {
                        await self.activateVirtualHID()
                    }
                case .disconnected, .error:
                    self.keyboardBridge.releaseAll()
                    Task { await self.virtualGamepad.stop() }
                    self.virtualHIDActive = false
                default: break
                }
            }
        }

        // ── Input report ─────────────────────────────────────────
        client.onInputReport = { [weak self] data in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.inputReportCount += 1

                // Only log first few reports to avoid flooding
                if self.inputReportCount <= 5 {
                    let hex = data.prefix(20).map { String(format: "%02X", $0) }.joined(separator: " ")
                    self.log("Input #\(self.inputReportCount): \(hex) (\(data.count) bytes)")
                } else if self.inputReportCount == 6 {
                    self.log("(further input reports suppressed — \(data.count) bytes each)")
                }
            }

            // Try to parse and forward to virtual HID
            if let state = InputParser.parse(data: data) {
                // Keyboard bridge (works now)
                self?.keyboardBridge.update(state: state)

                Task { @MainActor [weak self] in
                    await self?.virtualGamepad.update(state: state)
                }
                
                if state.anyButtonPressed {
                    Task { @MainActor [weak self] in
                        self?.log("Pressed: \(state.pressedButtons.joined(separator: ", "))")
                    }
                }
                
                let lx = String(format: "%.2f", state.leftStickX)
                let ly = String(format: "%.2f", state.leftStickY)
                if abs(state.leftStickX) > 0.1 || abs(state.leftStickY) > 0.1 {
                    Task { @MainActor [weak self] in
                        self?.log("Left Stick: (\(lx), \(ly))")
                    }
                }
                
                if let battery = state.batteryLevel {
                    Task { @MainActor [weak self] in self?.batteryLevel = battery }
                }
            }
        }

        client.startScanning()
        connectionStatus = .searching
        log("Scanning all BLE devices — put controller in pairing mode…")
    }

    func connectToDevice(_ device: DiscoveredPeripheral) {
        log("Manual connect → \"\(device.displayName)\"")
        log("  Services: \(device.advertisedServices)")
        log("  Mfg data: \(device.manufacturerHex)")
        bleClient?.connectToPeripheral(id: device.id)
    }

    func disconnect() {
        bleClient?.stopScanning()
        bleClient = nil
        connectionStatus = .disconnected
        discoveredDevices.removeAll()
        inputReportCount = 0

        keyboardBridge.releaseAll()
        Task { await virtualGamepad.stop() }
        virtualHIDActive = false
        log("Disconnected")
    }

    func handleVirtualHIDToggle() {
        if !isVirtualHIDEnabled {
            Task { await virtualGamepad.stop() }
            virtualHIDActive = false
        } else if connectionStatus == .connected {
            Task { await activateVirtualHID() }
        }
    }

    private func activateVirtualHID() async {
        let success = await virtualGamepad.start()
        if success {
            virtualHIDActive = true
            errorMessage = nil
            log("✅ Virtual gamepad created — should appear in Game Controllers")
        } else {
            virtualHIDActive = false
            errorMessage = "Virtual HID unavailable (entitlement needed)"
            log("⚠️ Virtual gamepad requires Apple Developer Program entitlement.")
            log("   The app still works — buttons display in-app.")
            log("   For native macOS game support, enroll at developer.apple.com")
        }
    }

    func log(_ message: String) {
        let formatter = DateFormatter()
        formatter.timeStyle = .medium
        let entry = "[\(formatter.string(from: Date()))] \(message)"
        logMessages.append(entry)
        if logMessages.count > 500 { logMessages.removeFirst(logMessages.count - 500) }
        logger.info("\(entry)")
    }
}
