//  ReportPacker.swift
//  Switch2BridgeDriver
//
//  Converts a `ControllerState` into the 15-byte HID input report
//  matching the INPUT section of HIDDescriptor.

import Foundation

enum ReportPacker {

    static func pack(state: ControllerState) -> Data {
        var r = Data(count: HIDDescriptor.inputReportSize)  // 15 bytes

        // ── Buttons (bytes 0–1) ──────────────────────────────────
        var btn: UInt16 = 0
        if state.buttonB       { btn |= 1 << 0  }
        if state.buttonA       { btn |= 1 << 1  }
        if state.buttonY       { btn |= 1 << 2  }
        if state.buttonX       { btn |= 1 << 3  }
        if state.buttonL       { btn |= 1 << 4  }
        if state.buttonR       { btn |= 1 << 5  }
        if state.buttonZL      { btn |= 1 << 6  }
        if state.buttonZR      { btn |= 1 << 7  }
        if state.buttonMinus   { btn |= 1 << 8  }
        if state.buttonPlus    { btn |= 1 << 9  }
        if state.buttonLStick  { btn |= 1 << 10 }
        if state.buttonRStick  { btn |= 1 << 11 }
        if state.buttonHome    { btn |= 1 << 12 }
        if state.buttonCapture { btn |= 1 << 13 }

        r[0] = UInt8(truncatingIfNeeded: btn)
        r[1] = UInt8(truncatingIfNeeded: btn >> 8)

        // ── Hat switch + padding (byte 2) ────────────────────────
        r[2] = state.hatSwitch & 0x0F

        // ── Axes (bytes 3–14) ────────────────────────────────────
        write16LE(UInt16(min(65535, max(0, (state.leftStickX + 1.0) * 32767.5))),   into: &r, at: 3)
        // Y axis is often inverted in HID, flip if needed. We do 1.0 - Y for standard down=positive
        write16LE(UInt16(min(65535, max(0, (-state.leftStickY + 1.0) * 32767.5))),   into: &r, at: 5)
        write16LE(UInt16(min(65535, max(0, (state.rightStickX + 1.0) * 32767.5))),  into: &r, at: 7)
        write16LE(UInt16(min(65535, max(0, (-state.rightStickY + 1.0) * 32767.5))),  into: &r, at: 9)
        write16LE(UInt16(min(65535, max(0, state.leftTrigger * 65535.0))),  into: &r, at: 11)
        write16LE(UInt16(min(65535, max(0, state.rightTrigger * 65535.0))), into: &r, at: 13)

        return r
    }

    @inline(__always)
    private static func write16LE(_ v: UInt16, into d: inout Data, at o: Int) {
        d[o]     = UInt8(truncatingIfNeeded: v)
        d[o + 1] = UInt8(truncatingIfNeeded: v >> 8)
    }
}
