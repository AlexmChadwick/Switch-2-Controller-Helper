//  InputParser.swift
//  Switch 2 Controller Helper
//
//  Parses 63-byte and 112-byte BLE input reports from the
//  Nintendo Switch 2 Pro Controller.
//
//  Data format reverse-engineered from:
//    • seitanmen/Joycon2forMac (Obj-C++/macOS)
//    • bitaxislabs/Switch2BLE (Swift/iOS)
//    • ndeadly/switch2_controller_research
//
//  Two report formats exist on different characteristics:
//
//  ┌─ 7FD2 "Full" (63 bytes) ─────────────────────────────┐
//  │ [0-1]   Packet ID (uint16 LE)                         │
//  │ [2]     Buttons byte 0 (Y,X,B,A,–,–,R,ZR)            │
//  │ [3]     Buttons byte 1 (−,+,RS,LS,Home,Cap,Chat,–)   │
//  │ [4]     Buttons byte 2 (↓,↑,→,←,–,–,L,ZL)            │
//  │ [5-6]   Analog triggers L, R (uint8 each)             │
//  │ [7-9]   Unknown / padding                              │
//  │ [10-12] Left stick  (3B → 2×12-bit)                   │
//  │ [13-15] Right stick (3B → 2×12-bit)                   │
//  │ [16-62] Extended (motion, battery, etc.)               │
//  └───────────────────────────────────────────────────────┘
//
//  ┌─ C0F8/C0F9 "Compact" (63B / 112B) ──────────────────┐
//  │ [0-1]   Packet ID (uint16 LE)                         │
//  │ [2]     Buttons byte 0                                 │
//  │ [3]     Buttons byte 1                                 │
//  │ [4]     Buttons byte 2                                 │
//  │ [5-7]   Left stick  (3B → 2×12-bit)                   │
//  │ [8-10]  Right stick (3B → 2×12-bit)                   │
//  │ [11]    Status flag (typically 0x30)                    │
//  │ [12+]   Extended data                                  │
//  └───────────────────────────────────────────────────────┘

import Foundation

// MARK: - Controller State

struct ControllerState: Sendable {

    // Face buttons
    var buttonA = false
    var buttonB = false
    var buttonX = false
    var buttonY = false

    // D-pad
    var dpadUp    = false
    var dpadDown  = false
    var dpadLeft  = false
    var dpadRight = false

    // Shoulders / Triggers (digital)
    var buttonL  = false
    var buttonR  = false
    var buttonZL = false
    var buttonZR = false

    // Stick clicks
    var leftStickClick  = false
    var rightStickClick = false

    // System buttons
    var buttonPlus    = false   // Start / +
    var buttonMinus   = false   // Select / −
    var buttonHome    = false
    var buttonCapture = false
    var buttonChat    = false   // New in Switch 2

    // Analog sticks (normalized −1.0 … 1.0, center = 0)
    var leftStickX:  Double = 0
    var leftStickY:  Double = 0
    var rightStickX: Double = 0
    var rightStickY: Double = 0

    // Analog triggers (0.0 … 1.0) — GameCube controller only
    var triggerL: Double = 0
    var triggerR: Double = 0
    var leftTrigger: Double { triggerL }
    var rightTrigger: Double { triggerR }
    var batteryLevel: Int? = nil
    var buttonRStick: Bool { rightStickClick }
    var buttonLStick: Bool { leftStickClick }

    // Raw 12-bit stick values (0–4095, center ≈ 2048)
    var rawLeftStickX:  UInt16 = 2048
    var rawLeftStickY:  UInt16 = 2048
    var rawRightStickX: UInt16 = 2048
    var rawRightStickY: UInt16 = 2048

    // Motion (populated after init commands sent)
    var accelX: Int16 = 0
    var accelY: Int16 = 0
    var accelZ: Int16 = 0
    var gyroX:  Int16 = 0
    var gyroY:  Int16 = 0
    var gyroZ:  Int16 = 0

    /// True if any button is currently pressed.
    var anyButtonPressed: Bool {
        buttonA || buttonB || buttonX || buttonY ||
        dpadUp || dpadDown || dpadLeft || dpadRight ||
        buttonL || buttonR || buttonZL || buttonZR ||
        leftStickClick || rightStickClick ||
        buttonPlus || buttonMinus || buttonHome ||
        buttonCapture || buttonChat
    }

    // MARK: Derived

    var hatSwitch: UInt8 {
        switch (dpadUp, dpadRight, dpadDown, dpadLeft) {
        case (true,  false, false, false): return 0
        case (true,  true,  false, false): return 1
        case (false, true,  false, false): return 2
        case (false, true,  true,  false): return 3
        case (false, false, true,  false): return 4
        case (false, false, true,  true):  return 5
        case (false, false, false, true):  return 6
        case (true,  false, false, true):  return 7
        default:                           return 0x0F
        }
    }

    static let neutral = ControllerState()

    /// Human-readable list of pressed buttons.
    var pressedButtons: [String] {
        var n: [String] = []
        if buttonA       { n.append("A") }
        if buttonB       { n.append("B") }
        if buttonX       { n.append("X") }
        if buttonY       { n.append("Y") }
        if dpadUp        { n.append("↑") }
        if dpadDown      { n.append("↓") }
        if dpadLeft      { n.append("←") }
        if dpadRight     { n.append("→") }
        if buttonL       { n.append("L") }
        if buttonR       { n.append("R") }
        if buttonZL      { n.append("ZL") }
        if buttonZR      { n.append("ZR") }
        if leftStickClick  { n.append("LS") }
        if rightStickClick { n.append("RS") }
        if buttonPlus    { n.append("+") }
        if buttonMinus   { n.append("−") }
        if buttonHome    { n.append("Home") }
        if buttonCapture { n.append("Capture") }
        if buttonChat    { n.append("Chat") }
        return n
    }
}

// MARK: - Input Parser

enum InputParser {

    /// Deadzone in raw units (~5% of 2048).
    private static let deadzone: Double = 100.0
    private static let stickCenter: Double = 2048.0
    private static let stickMax: Double = 2048.0

    // ──────────────────────────────────────────────────────
    // MARK: Public
    // ──────────────────────────────────────────────────────

    static func debugButtonBytes(data: Data) -> String {
        guard data.count >= 5 else { return "Data too short" }
        let b = [UInt8](data)
        var lines: [String] = []

        let labels2: [(UInt8, String)] = [
            (0x01, "B"),  (0x02, "A"),  (0x04, "Y"),  (0x08, "X"),
            (0x10, "R?"), (0x20, "ZR?"), (0x40, "+"),  (0x80, "RS")
        ]
        let labels3: [(UInt8, String)] = [
            (0x01, "D↓"), (0x02, "D→"), (0x04, "D←"), (0x08, "D↑"),
            (0x10, "L"),  (0x20, "ZL"), (0x40, "−"),  (0x80, "LS")
        ]
        let labels4: [(UInt8, String)] = [
            (0x01, "Home"), (0x02, "Cap"), (0x04, "b4.2?"), (0x08, "b4.3?"),
            (0x10, "Chat"), (0x20, "b4.5?"), (0x40, "b4.6?"), (0x80, "b4.7?")
        ]

        let active2 = labels2.filter { b[2] & $0.0 != 0 }.map(\.1)
        let active3 = labels3.filter { b[3] & $0.0 != 0 }.map(\.1)
        let active4 = labels4.filter { b[4] & $0.0 != 0 }.map(\.1)

        let hex2 = String(format: "0x%02X", b[2])
        let hex3 = String(format: "0x%02X", b[3])
        let hex4 = String(format: "0x%02X", b[4])

        if b[2] != 0 { lines.append("b[2]=\(hex2): \(active2.joined(separator: " "))") }
        if b[3] != 0 { lines.append("b[3]=\(hex3): \(active3.joined(separator: " "))") }
        if b[4] != 0 { lines.append("b[4]=\(hex4): \(active4.joined(separator: " "))") }

        return lines.isEmpty ? "(no buttons)" : lines.joined(separator: " | ")
    }

    /// Parse a raw BLE report into a ControllerState.
    /// Handles both 63-byte (7FD2/C0F8) and 112-byte (C0F9) reports.
    static func parse(data: Data) -> ControllerState? {
        guard data.count >= 16 else { return nil }

        let bytes = [UInt8](data)
        var state = ControllerState()

        // ── Buttons (bytes 2–4, identical in all formats) ──
        parseButtons(bytes, &state)

        // ── Detect format and parse sticks ──────────────────
        if data.count >= 112 {
            // C0F9 extended — sticks at bytes 5–10
            parseSticks(bytes, leftOff: 5, rightOff: 8, &state)

        } else if data.count >= 63 {
            // 63-byte: could be 7FD2 ("full") or C0F8 ("compact")
            // Heuristic: C0F8 always has 0x30 at byte 11
            if bytes[11] == 0x30 {
                // C0F8 compact — sticks at bytes 5–10
                parseSticks(bytes, leftOff: 5, rightOff: 8, &state)
            } else {
                // 7FD2 full — triggers at 5–6, sticks at 10–15
                parseSticks(bytes, leftOff: 10, rightOff: 13, &state)
                state.triggerL = Double(bytes[5]) / 255.0
                state.triggerR = Double(bytes[6]) / 255.0
            }

        } else {
            // Unexpected size — still try to parse with 7FD2 layout
            parseSticks(bytes, leftOff: 10, rightOff: 13, &state)
        }

        // ── Motion (7FD2 extended region, bytes 48–59) ──────
        if data.count >= 60 && bytes[11] != 0x30 {
            parseMotion(bytes, &state)
        }

        return state
    }

    // ──────────────────────────────────────────────────────
    // MARK: Buttons
    // ──────────────────────────────────────────────────────

    private static func parseButtons(_ b: [UInt8],
                                     _ s: inout ControllerState) {
        guard b.count >= 5 else { return }

        let b0 = b[2]   // Face + right shoulder + plus + RS
        let b1 = b[3]   // D-pad + left shoulder + minus + LS
        let b2 = b[4]   // System buttons + Chat

        // ── Byte 2: Face buttons + right side ────────────
        s.buttonB  = b0 & 0x01 != 0   // ✅ verified
        s.buttonA  = b0 & 0x02 != 0   // ✅ verified
        s.buttonY  = b0 & 0x04 != 0   // ✅ verified
        s.buttonX  = b0 & 0x08 != 0   // ✅ verified
        s.buttonR  = b0 & 0x10 != 0   // ⚠️ verify with debug
        s.buttonZR = b0 & 0x20 != 0   // ⚠️ verify with debug
        s.buttonPlus      = b0 & 0x40 != 0 // ✅ verified
        s.rightStickClick = b0 & 0x80 != 0 // ✅ verified

        // ── Byte 3: D-pad + left side ────────────────────
        s.dpadDown  = b1 & 0x01 != 0  // ✅ verified
        s.dpadRight = b1 & 0x02 != 0  // ✅ verified
        s.dpadLeft  = b1 & 0x04 != 0  // ✅ verified
        s.dpadUp    = b1 & 0x08 != 0  // ✅ verified
        s.buttonL   = b1 & 0x10 != 0  // ✅ verified
        s.buttonZL  = b1 & 0x20 != 0  // ✅ verified
        s.buttonMinus    = b1 & 0x40 != 0 // ✅ verified
        s.leftStickClick = b1 & 0x80 != 0 // ✅ verified

        // ── Byte 4: System + Chat ────────────────────────
        s.buttonHome    = b2 & 0x01 != 0 // ✅ verified
        s.buttonCapture = b2 & 0x02 != 0 // ✅ verified
        s.buttonChat    = b2 & 0x10 != 0 // ✅ verified
    }

    // ──────────────────────────────────────────────────────
    // MARK: Sticks
    // ──────────────────────────────────────────────────────

    /// Decode two 12-bit stick axes from 3 bytes.
    ///
    ///     X = byte0 | ((byte1 & 0x0F) << 8)    → 0–4095
    ///     Y = (byte1 >> 4) | (byte2 << 4)       → 0–4095
    ///
    private static func parseSticks(_ b: [UInt8],
                                    leftOff lo: Int,
                                    rightOff ro: Int,
                                    _ s: inout ControllerState) {
        guard b.count > ro + 2 else { return }

        let lx = UInt16(b[lo])     | (UInt16(b[lo + 1] & 0x0F) << 8)
        let ly = UInt16(b[lo + 1] >> 4) | (UInt16(b[lo + 2]) << 4)

        let rx = UInt16(b[ro])     | (UInt16(b[ro + 1] & 0x0F) << 8)
        let ry = UInt16(b[ro + 1] >> 4) | (UInt16(b[ro + 2]) << 4)

        s.rawLeftStickX  = lx
        s.rawLeftStickY  = ly
        s.rawRightStickX = rx
        s.rawRightStickY = ry

        s.leftStickX  = normalize(Double(lx))
        s.leftStickY  = normalize(Double(ly))
        s.rightStickX = normalize(Double(rx))
        s.rightStickY = normalize(Double(ry))
    }

    private static func normalize(_ raw: Double) -> Double {
        let c = raw - stickCenter
        if abs(c) < deadzone { return 0.0 }
        let adj = c > 0
            ? (c - deadzone) / (stickMax - deadzone)
            : (c + deadzone) / (stickMax - deadzone)
        return max(-1.0, min(1.0, adj))
    }

    // ──────────────────────────────────────────────────────
    // MARK: Motion (7FD2 only, bytes 48–59)
    // ──────────────────────────────────────────────────────

    private static func parseMotion(_ b: [UInt8],
                                    _ s: inout ControllerState) {
        guard b.count >= 60 else { return }
        s.accelX = int16LE(b, 48)
        s.accelY = int16LE(b, 50)
        s.accelZ = int16LE(b, 52)
        s.gyroX  = int16LE(b, 54)
        s.gyroY  = int16LE(b, 56)
        s.gyroZ  = int16LE(b, 58)
    }

    private static func int16LE(_ b: [UInt8], _ o: Int) -> Int16 {
        Int16(bitPattern: UInt16(b[o]) | UInt16(b[o + 1]) << 8)
    }
}
