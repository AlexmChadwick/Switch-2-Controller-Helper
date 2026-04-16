import Foundation
import CoreHID
import os

actor VirtualGamepad: HIDVirtualDeviceDelegate {

    private let logger = Logger(subsystem: "com.switch2bridge.driver",
                                category: "VirtualHID")

    private var device: HIDVirtualDevice?
    private var reportBuffer = [UInt8](repeating: 0, count: 10)

    /// Whether the virtual device was created successfully.
    var isActive: Bool { device != nil }

    // MARK: - Lifecycle

    func start() async -> Bool {
        let descriptor = VirtualGamepad.gamepadDescriptor

        let props = HIDVirtualDevice.Properties(
            descriptor: descriptor,
            vendorID: 0x057E,
            productID: 0x2009,
            product: "Switch 2 Pro Controller",
            manufacturer: "Nintendo"
        )

        guard let dev = HIDVirtualDevice(properties: props) else {
            logger.error("❌ Failed to create virtual gamepad.")
            logger.error("   Check: com.apple.developer.hid.virtual.device entitlement")
            return false
        }
        
        do {
            try await dev.activate(delegate: self)
            device = dev
            await sendNeutral()
            logger.info("✅ Virtual gamepad created — should appear in Game Controllers")
            return true
        } catch {
            logger.error("❌ Failed to activate virtual gamepad: \\(error.localizedDescription)")
            return false
        }
    }

    func stop() {
        device = nil
        logger.info("Virtual gamepad removed")
    }

    // MARK: - Update from Controller State

    func update(state: ControllerState) {
        guard let dev = device else { return }

        // Report layout (10 bytes):
        //   [0] Report ID = 0x01
        //   [1] Buttons 1–8:  A(1) B(2) X(3) Y(4) L(5) R(6) ZL(7) ZR(8)
        //   [2] Buttons 9–16: +(9) −(10) LS(11) RS(12) Home(13) Cap(14) Chat(15)
        //   [3] Hat switch (0–7 = directions, 0x0F = neutral) | 4-bit padding
        //   [4] Left Stick X   (0–255, center 128)
        //   [5] Left Stick Y   (0–255, center 128)
        //   [6] Right Stick X  (0–255, center 128)
        //   [7] Right Stick Y  (0–255, center 128)
        //   [8] Left Trigger   (0–255)
        //   [9] Right Trigger  (0–255)

        reportBuffer[0] = 0x01  // Report ID

        // ── Buttons byte 1 (bits 0–7) ───────────────────
        var btn1: UInt8 = 0
        if state.buttonA  { btn1 |= 0x01 }
        if state.buttonB  { btn1 |= 0x02 }
        if state.buttonX  { btn1 |= 0x04 }
        if state.buttonY  { btn1 |= 0x08 }
        if state.buttonL  { btn1 |= 0x10 }
        if state.buttonR  { btn1 |= 0x20 }
        if state.buttonZL { btn1 |= 0x40 }
        if state.buttonZR { btn1 |= 0x80 }
        reportBuffer[1] = btn1

        // ── Buttons byte 2 (bits 8–15) ──────────────────
        var btn2: UInt8 = 0
        if state.buttonPlus    { btn2 |= 0x01 }
        if state.buttonMinus   { btn2 |= 0x02 }
        if state.leftStickClick  { btn2 |= 0x04 }
        if state.rightStickClick { btn2 |= 0x08 }
        if state.buttonHome    { btn2 |= 0x10 }
        if state.buttonCapture { btn2 |= 0x20 }
        if state.buttonChat    { btn2 |= 0x40 }
        reportBuffer[2] = btn2

        // ── Hat switch (D-pad) ───────────────────────────
        reportBuffer[3] = hatValue(
            up: state.dpadUp, down: state.dpadDown,
            left: state.dpadLeft, right: state.dpadRight
        )

        // ── Sticks (−1.0…1.0 → 0…255) ──────────────────
        reportBuffer[4] = stickToU8(state.leftStickX)
        reportBuffer[5] = stickToU8(-state.leftStickY)  // Y inverted
        reportBuffer[6] = stickToU8(state.rightStickX)
        reportBuffer[7] = stickToU8(-state.rightStickY)

        // ── Triggers (0.0…1.0 → 0…255) ──────────────────
        reportBuffer[8] = UInt8(min(255, max(0, Int(state.triggerL * 255))))
        reportBuffer[9] = UInt8(min(255, max(0, Int(state.triggerR * 255))))

        // ── Send ─────────────────────────────────────────
        sendReport()
    }

    // MARK: - Private

    private func sendNeutral() {
        reportBuffer = [0x01, 0, 0, 0x0F, 128, 128, 128, 128, 0, 0]
        sendReport()
    }

    private func sendReport() {
        guard let dev = device else { return }
        let now = SuspendingClock.now
        let data = Data(reportBuffer)
        Task {
            do {
                try await dev.dispatchInputReport(data: data, timestamp: now)
            } catch {
                logger.error("Failed to send virtual HID report: \\(error.localizedDescription)")
            }
        }
    }

    private func stickToU8(_ v: Double) -> UInt8 {
        UInt8(min(255, max(0, Int((v + 1.0) * 127.5))))
    }

    private func hatValue(up: Bool, down: Bool,
                          left: Bool, right: Bool) -> UInt8 {
        switch (up, right, down, left) {
        case (true,  false, false, false): return 0  // N
        case (true,  true,  false, false): return 1  // NE
        case (false, true,  false, false): return 2  // E
        case (false, true,  true,  false): return 3  // SE
        case (false, false, true,  false): return 4  // S
        case (false, false, true,  true):  return 5  // SW
        case (false, false, false, true):  return 6  // W
        case (true,  false, false, true):  return 7  // NW
        default:                           return 0x0F // neutral
        }
    }

    // MARK: - HID Report Descriptor

    /// Standard gamepad descriptor: 16 buttons + hat + 4 axes + 2 triggers.
    /// macOS Game Controller framework auto-detects this format.
    static let gamepadDescriptor: Data = {
        let bytes: [UInt8] = [
            0x05, 0x01,        // Usage Page (Generic Desktop)
            0x09, 0x05,        // Usage (Game Pad)
            0xA1, 0x01,        // Collection (Application)
            0x85, 0x01,        //   Report ID (1)

            // 16 Buttons
            0x05, 0x09,        //   Usage Page (Button)
            0x19, 0x01,        //   Usage Minimum (1)
            0x29, 0x10,        //   Usage Maximum (16)
            0x15, 0x00,        //   Logical Minimum (0)
            0x25, 0x01,        //   Logical Maximum (1)
            0x75, 0x01,        //   Report Size (1)
            0x95, 0x10,        //   Report Count (16)
            0x81, 0x02,        //   Input (Data, Var, Abs)

            // Hat Switch (D-pad)
            0x05, 0x01,        //   Usage Page (Generic Desktop)
            0x09, 0x39,        //   Usage (Hat Switch)
            0x15, 0x00,        //   Logical Minimum (0)
            0x25, 0x07,        //   Logical Maximum (7)
            0x35, 0x00,        //   Physical Minimum (0)
            0x46, 0x3B, 0x01,  //   Physical Maximum (315)
            0x65, 0x14,        //   Unit (Degrees)
            0x75, 0x04,        //   Report Size (4)
            0x95, 0x01,        //   Report Count (1)
            0x81, 0x42,        //   Input (Data, Var, Abs, Null)

            // 4-bit padding
            0x75, 0x04,        //   Report Size (4)
            0x95, 0x01,        //   Report Count (1)
            0x81, 0x01,        //   Input (Const)

            // 4 Axes (LX, LY, RX, RY)
            0x05, 0x01,        //   Usage Page (Generic Desktop)
            0x09, 0x30,        //   Usage (X)
            0x09, 0x31,        //   Usage (Y)
            0x09, 0x32,        //   Usage (Z)
            0x09, 0x35,        //   Usage (Rz)
            0x15, 0x00,        //   Logical Minimum (0)
            0x26, 0xFF, 0x00,  //   Logical Maximum (255)
            0x75, 0x08,        //   Report Size (8)
            0x95, 0x04,        //   Report Count (4)
            0x81, 0x02,        //   Input (Data, Var, Abs)

            // 2 Triggers (LT, RT)
            0x09, 0x33,        //   Usage (Rx)
            0x09, 0x34,        //   Usage (Ry)
            0x15, 0x00,        //   Logical Minimum (0)
            0x26, 0xFF, 0x00,  //   Logical Maximum (255)
            0x75, 0x08,        //   Report Size (8)
            0x95, 0x02,        //   Report Count (2)
            0x81, 0x02,        //   Input (Data, Var, Abs)

            0xC0               // End Collection
        ]
        return Data(bytes)
    }()

    // MARK: - HIDVirtualDeviceDelegate Conformance

    nonisolated func hidVirtualDevice(
        _ device: HIDVirtualDevice,
        receivedSetReportRequestOfType type: HIDReportType,
        id: HIDReportID?,
        data: Data
    ) async throws {
        // Output report handling can be added here
        print("VirtualGamepad: received set report")
    }

    nonisolated func hidVirtualDevice(
        _ device: HIDVirtualDevice,
        receivedGetReportRequestOfType type: HIDReportType,
        id: HIDReportID?,
        maxSize: Int
    ) async throws -> Data {
        // Return 10 bytes of zeroes / neutral state
        return Data([0x01, 0, 0, 0x0F, 128, 128, 128, 128, 0, 0])
    }
}
