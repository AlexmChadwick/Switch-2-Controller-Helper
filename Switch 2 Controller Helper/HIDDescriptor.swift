//  HIDDescriptor.swift
//  Switch2BridgeDriver
//
//  Complete HID Report Descriptor: 90 bytes.
//
//  ┌───────────────────────────────────────────────────────────────┐
//  │  INPUT Report — 15 bytes (no Report ID)                       │
//  │                                                               │
//  │  Offset  Size      Field                                      │
//  │  ──────  ────────  ──────────────────────────────────────────  │
//  │  0–1     16 bits   Buttons 1–16 (LSB = Button 1)              │
//  │  2       4 bits    Hat switch (0–7 compass, 0xF = neutral)    │
//  │  2       4 bits    Padding (upper nibble)                     │
//  │  3–4     16 bits   X  — Left Stick X  (LE u16)               │
//  │  5–6     16 bits   Y  — Left Stick Y  (LE u16)               │
//  │  7–8     16 bits   Z  — Right Stick X (LE u16)               │
//  │  9–10    16 bits   Rz — Right Stick Y (LE u16)               │
//  │  11–12   16 bits   Rx — Left Trigger  (LE u16)               │
//  │  13–14   16 bits   Ry — Right Trigger (LE u16)               │
//  ├───────────────────────────────────────────────────────────────┤
//  │  OUTPUT Report — 8 bytes (no Report ID)                       │
//  │                                                               │
//  │  Offset  Size      Field                                      │
//  │  ──────  ────────  ──────────────────────────────────────────  │
//  │  0–3     4 bytes   Left motor HD Rumble data                  │
//  │  4–7     4 bytes   Right motor HD Rumble data                 │
//  │                                                               │
//  │  Vendor-defined usage page 0xFF00.                            │
//  │  Steam and emulators use this to send rumble commands.        │
//  │  For simple (strong, weak) clients, bytes 0–1 are mapped      │
//  │  by RumbleEncoder.                                            │
//  └───────────────────────────────────────────────────────────────┘

import Foundation

enum HIDDescriptor {

    /// Input report payload size (bytes).
    static let inputReportSize: Int  = 15

    /// Output report payload size (bytes).
    static let outputReportSize: Int = 8

    /// The full HID Report Descriptor (90 bytes).
    static let gamepadDescriptor: Data = {
        let d: [UInt8] = [
            // ═══════════════════════════════════════════════════
            //  Application Collection: Game Pad
            // ═══════════════════════════════════════════════════
            0x05, 0x01,             // Usage Page (Generic Desktop)
            0x09, 0x05,             // Usage (Game Pad)
            0xA1, 0x01,             // Collection (Application)

            // ───── INPUT: 16 Buttons (2 bytes) ──────────────────
            0x05, 0x09,             //   Usage Page (Button)
            0x19, 0x01,             //   Usage Minimum (Button 1)
            0x29, 0x10,             //   Usage Maximum (Button 16)
            0x15, 0x00,             //   Logical Minimum (0)
            0x25, 0x01,             //   Logical Maximum (1)
            0x75, 0x01,             //   Report Size  (1)
            0x95, 0x10,             //   Report Count (16)
            0x81, 0x02,             //   Input (Data, Var, Abs)

            // ───── INPUT: Hat Switch (4 bits) ───────────────────
            0x05, 0x01,             //   Usage Page (Generic Desktop)
            0x09, 0x39,             //   Usage (Hat Switch)
            0x15, 0x00,             //   Logical Minimum (0)
            0x25, 0x07,             //   Logical Maximum (7)
            0x35, 0x00,             //   Physical Minimum (0°)
            0x46, 0x3B, 0x01,       //   Physical Maximum (315°)
            0x65, 0x14,             //   Unit (Eng Rot: Degree)
            0x75, 0x04,             //   Report Size  (4)
            0x95, 0x01,             //   Report Count (1)
            0x81, 0x42,             //   Input (Data, Var, Abs, Null State)

            // ───── INPUT: Padding (4 bits) ──────────────────────
            0x75, 0x04,
            0x95, 0x01,
            0x81, 0x01,             //   Input (Constant)

            // ───── Clear unit ───────────────────────────────────
            0x65, 0x00,

            // ───── INPUT: 6 × 16-bit Axes (12 bytes) ───────────
            0x05, 0x01,             //   Usage Page (Generic Desktop)
            0x09, 0x30,             //   Usage (X)
            0x09, 0x31,             //   Usage (Y)
            0x09, 0x32,             //   Usage (Z)
            0x09, 0x35,             //   Usage (Rz)
            0x09, 0x33,             //   Usage (Rx)
            0x09, 0x34,             //   Usage (Ry)
            0x15, 0x00,             //   Logical Minimum (0)
            0x27, 0xFF, 0xFF,
                  0x00, 0x00,       //   Logical Maximum (65535)
            0x75, 0x10,             //   Report Size  (16)
            0x95, 0x06,             //   Report Count (6)
            0x81, 0x02,             //   Input (Data, Var, Abs)

            // ───── OUTPUT: 8-byte Rumble (vendor-defined) ───────
            0x06, 0x00, 0xFF,       //   Usage Page (Vendor Defined 0xFF00)
            0x09, 0x01,             //   Usage (Vendor Usage 1)
            0x75, 0x08,             //   Report Size  (8)
            0x95, 0x08,             //   Report Count (8)
            0x91, 0x02,             //   Output (Data, Var, Abs)

            // ═══════════════════════════════════════════════════
            0xC0                    // End Collection
        ]
        assert(d.count == 90, "Descriptor must be exactly 90 bytes")
        return Data(d)
    }()
}
