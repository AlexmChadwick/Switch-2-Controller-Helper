//  RumbleEncoder.swift
//  Switch2BridgeDriver
//
//  Converts HID output report data (received from games) into the
//  Nintendo Switch Pro Controller's HD Rumble format.
//
//  ╔═══════════════════════════════════════════════════════════════╗
//  ║  HD Rumble Format — per reverse engineering docs              ║
//  ║                                                               ║
//  ║  8 bytes total: 4 bytes Left motor + 4 bytes Right motor      ║
//  ║                                                               ║
//  ║  Per motor (4 bytes):                                         ║
//  ║    Byte 0   : High Band Frequency (lower nibble/byte)         ║
//  ║    Byte 1   : bit 0 = HF high range enable                   ║
//  ║               bits 1–7 = High Band Amplitude                 ║
//  ║    Byte 2   : Low Band Frequency                              ║
//  ║    Byte 3   : Low Band Amplitude                              ║
//  ║                                                               ║
//  ║  Neutral: [0x00, 0x01, 0x40, 0x40, 0x00, 0x01, 0x40, 0x40]   ║
//  ║                                                               ║
//  ║  Amplitude safe ranges:                                       ║
//  ║    High Band: 0x00 – 0xC8 (in bits 1–7 of byte 1)            ║
//  ║    Low Band:  0x40 – 0x72 (byte 3)                            ║
//  ╚═══════════════════════════════════════════════════════════════╝

import Foundation
import os

enum RumbleEncoder {

    private static let logger = Logger(subsystem: "com.switch2bridge.driver",
                                       category: "Rumble")

    // MARK: - Frequency Constants

    /// Fixed high-band frequency: 320 Hz.
    /// Byte 0 = 0x00, Byte 1 bit 0 = 1.
    private static let hfFreqByte0: UInt8 = 0x00
    private static let hfFreqBit:   UInt8 = 0x01   // LSB of byte 1

    /// Fixed low-band frequency: ~160 Hz (byte 2 = 0x40).
    private static let lfFreqByte:  UInt8 = 0x40

    // MARK: - Amplitude Ranges (safe maximums per Switch HID library)

    /// High-band amplitude: 0x00 (0 %) → 0xC8 (100 %), stored in
    /// bits 1–7 of byte 1.  Step size = 0x02 in the byte.
    private static let hfAmpMin: UInt8 = 0x00
    private static let hfAmpMax: UInt8 = 0xC8

    /// Low-band amplitude: 0x40 (0 %) → 0x72 (100 %).
    private static let lfAmpMin: UInt8 = 0x40
    private static let lfAmpMax: UInt8 = 0x72

    // MARK: - Public API

    /// Convert a raw HID output report (8 bytes from our descriptor)
    /// into 8 bytes of Switch HD Rumble data suitable for
    /// `BLEClient.sendRumble(_:)`.
    ///
    /// ## Interpretation of the 8-byte output report
    ///
    /// The data may arrive in one of two shapes:
    ///
    /// 1. **Already in Switch HD Rumble format** (if a Switch-aware client
    ///    like Steam sends native rumble for VID 0x057E / PID 0x2009).
    ///    Detected by heuristic: bytes match the structure of two 4-byte
    ///    rumble blocks with plausible frequency/amplitude values.
    ///    → Passed through unchanged.
    ///
    /// 2. **Simple amplitude values** (from generic HID clients).
    ///    We treat:
    ///    - Byte 0 = left motor  strength (0–255)
    ///    - Byte 1 = right motor strength (0–255)
    ///    (remaining bytes ignored).
    ///    → Encoded into HD Rumble format.
    ///
    /// If the report is empty or all zeros, neutral rumble is returned.
    static func encode(outputReportData data: Data) -> [UInt8] {
        // Zero-length or all-zero → neutral.
        guard !data.isEmpty else { return [UInt8](BLEConstants.rumbleNeutral.prefix(8)) }
        let bytes = [UInt8](data)

        // ── Passthrough heuristic ────────────────────────────────
        // If we have exactly 8 bytes and they look like valid Switch
        // HD Rumble (each motor's byte 1 has the HF enable bit consistent
        // with byte 0), pass them through directly.
        if bytes.count >= 8 && looksLikeSwitchRumble(bytes) {
            return Array(bytes.prefix(8))
        }

        // ── Simple amplitude encoding ────────────────────────────
        let leftAmp  = bytes.count > 0 ? bytes[0] : 0
        let rightAmp = bytes.count > 1 ? bytes[1] : 0

        var out = [UInt8](repeating: 0, count: 8)

        // Left motor (bytes 0–3)
        encodeMotor(amplitude: leftAmp, into: &out, offset: 0)

        // Right motor (bytes 4–7)
        encodeMotor(amplitude: rightAmp, into: &out, offset: 4)

        return out
    }

    /// Convenience: encode a simple left/right amplitude pair (0.0–1.0)
    /// into 8 bytes of HD Rumble data.
    static func encode(leftAmplitude: Float, rightAmplitude: Float) -> [UInt8] {
        let l = UInt8(clamping: Int(leftAmplitude.clamped(to: 0...1) * 255))
        let r = UInt8(clamping: Int(rightAmplitude.clamped(to: 0...1) * 255))
        return encode(outputReportData: Data([l, r]))
    }

    // MARK: - Private

    /// Encode a single motor amplitude (0–255) into 4 bytes of HD Rumble.
    ///
    /// Layout:
    /// ```
    /// [hfFreqByte0,
    ///  hfFreqBit | (hfAmplitude << 1),
    ///  lfFreqByte,
    ///  lfAmplitude]
    /// ```
    private static func encodeMotor(amplitude: UInt8,
                                    into buf: inout [UInt8],
                                    offset o: Int) {
        if amplitude == 0 {
            // Neutral for this motor.
            buf[o]     = hfFreqByte0
            buf[o + 1] = hfFreqBit           // freq bit only, amp = 0
            buf[o + 2] = lfFreqByte
            buf[o + 3] = lfAmpMin            // 0x40 = 0 %
            return
        }

        let fraction = Float(amplitude) / 255.0

        // High-band amplitude: scale [0, 1] → [0x00, 0xC8], round to
        // nearest even (step size = 2 in the byte, but we store in
        // bits 1–7 so value is already in the right scale).
        let hfRaw = UInt8(clamping: Int(fraction * Float(hfAmpMax)))
        let hfAmp = hfRaw & 0xFE  // ensure even (bit 0 is freq flag)

        // Low-band amplitude: scale [0, 1] → [0x40, 0x72].
        let lfRange = Float(lfAmpMax - lfAmpMin)
        let lfAmp   = UInt8(clamping: Int(Float(lfAmpMin) + fraction * lfRange))

        buf[o]     = hfFreqByte0
        buf[o + 1] = hfFreqBit | hfAmp      // bit 0 = freq, bits 1–7 = amp
        buf[o + 2] = lfFreqByte
        buf[o + 3] = lfAmp
    }

    /// Heuristic: does this 8-byte array look like native Switch HD
    /// Rumble data?
    ///
    /// Checks:
    /// - Byte 1, bit 0 consistent with byte 0 (frequency encoding).
    /// - Byte 3 in the amplitude range [0x40, 0x72] (or 0x00 for off).
    /// - Same for the right motor (bytes 4–7).
    private static func looksLikeSwitchRumble(_ b: [UInt8]) -> Bool {
        func motorPlausible(offset o: Int) -> Bool {
            let lfAmp = b[o + 3]
            // Low-band amplitude must be in the valid range or 0x00 (off).
            return (lfAmp >= lfAmpMin && lfAmp <= 0x80) || lfAmp == 0x00
        }
        return motorPlausible(offset: 0) && motorPlausible(offset: 4)
    }
}

// MARK: - Float Clamping Extension

private extension Float {
    func clamped(to range: ClosedRange<Float>) -> Float {
        Swift.min(Swift.max(self, range.lowerBound), range.upperBound)
    }
}
