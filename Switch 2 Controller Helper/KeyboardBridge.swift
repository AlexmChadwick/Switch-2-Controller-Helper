//  KeyboardBridge.swift
//  Switch 2 Controller Helper
//
//  Bridges controller input to keyboard events using CGEvent.
//  Works without Apple Developer Program entitlement.
//
//  ⚠️ Requires: Accessibility permission
//     System Settings → Privacy & Security → Accessibility → enable app

import Foundation
import CoreGraphics
import os

final class KeyboardBridge {

    private let logger = Logger(subsystem: "com.switch2bridge.driver",
                                category: "Keyboard")

    /// Default key bindings (customizable later).
    /// Maps controller buttons to CGKeyCode values.
    struct Bindings {
        // Face buttons → arrow-style (common for emulators)
        var buttonA:  CGKeyCode = 0x00  // A key
        var buttonB:  CGKeyCode = 0x0B  // B key
        var buttonX:  CGKeyCode = 0x07  // X key
        var buttonY:  CGKeyCode = 0x10  // Y key

        // D-pad → arrow keys
        var dpadUp:    CGKeyCode = 0x7E  // ↑
        var dpadDown:  CGKeyCode = 0x7D  // ↓
        var dpadLeft:  CGKeyCode = 0x7B  // ←
        var dpadRight: CGKeyCode = 0x7C  // →

        // Shoulders
        var buttonL:  CGKeyCode = 0x0C  // Q
        var buttonR:  CGKeyCode = 0x0E  // E
        var buttonZL: CGKeyCode = 0x09  // V
        var buttonZR: CGKeyCode = 0x01  // S... wait

        // Let me use more standard emulator-friendly keys
        // Actually let me use a simpler mapping
    }

    // Track which keys are currently held
    private var heldKeys: Set<CGKeyCode> = []
    private var previousState = ControllerState()

    var isEnabled: Bool = true

    // ── Key Codes ────────────────────────────────────────
    // These are CGKeyCode values (not characters)
    // Users can customize these later

    struct KeyMap: Sendable {
        var a:       CGKeyCode = 0x07  // X key (Nintendo A → keyboard X)
        var b:       CGKeyCode = 0x06  // Z key (Nintendo B → keyboard Z)
        var x:       CGKeyCode = 0x01  // S key
        var y:       CGKeyCode = 0x00  // A key
        var l:       CGKeyCode = 0x0C  // Q
        var r:       CGKeyCode = 0x0E  // E
        var zl:      CGKeyCode = 0x09  // V
        var zr:      CGKeyCode = 0x03  // F
        var plus:    CGKeyCode = 0x24  // Return
        var minus:   CGKeyCode = 0x30  // Tab
        var home:    CGKeyCode = 0x35  // Escape
        var capture: CGKeyCode = 0x31  // Space... actually
        var chat:    CGKeyCode = 0x2F  // Period
        var ls:      CGKeyCode = 0x0F  // R
        var rs:      CGKeyCode = 0x11  // T
        var up:      CGKeyCode = 0x7E  // ↑
        var down:    CGKeyCode = 0x7D  // ↓
        var left:    CGKeyCode = 0x7B  // ←
        var right:   CGKeyCode = 0x7C  // →
    }

    var keyMap = KeyMap()

    // MARK: - Update

    func update(state: ControllerState) {
        guard isEnabled else { return }

        setKey(keyMap.a,       pressed: state.buttonA)
        setKey(keyMap.b,       pressed: state.buttonB)
        setKey(keyMap.x,       pressed: state.buttonX)
        setKey(keyMap.y,       pressed: state.buttonY)
        setKey(keyMap.l,       pressed: state.buttonL)
        setKey(keyMap.r,       pressed: state.buttonR)
        setKey(keyMap.zl,      pressed: state.buttonZL)
        setKey(keyMap.zr,      pressed: state.buttonZR)
        setKey(keyMap.plus,    pressed: state.buttonPlus)
        setKey(keyMap.minus,   pressed: state.buttonMinus)
        setKey(keyMap.home,    pressed: state.buttonHome)
        setKey(keyMap.capture, pressed: state.buttonCapture)
        setKey(keyMap.chat,    pressed: state.buttonChat)
        setKey(keyMap.ls,      pressed: state.leftStickClick)
        setKey(keyMap.rs,      pressed: state.rightStickClick)
        setKey(keyMap.up,      pressed: state.dpadUp)
        setKey(keyMap.down,    pressed: state.dpadDown)
        setKey(keyMap.left,    pressed: state.dpadLeft)
        setKey(keyMap.right,   pressed: state.dpadRight)

        // Left stick → WASD (if stick is beyond threshold)
        setKey(0x0D, pressed: state.leftStickY > 0.5)   // W
        setKey(0x01, pressed: state.leftStickY < -0.5)   // S
        setKey(0x00, pressed: state.leftStickX < -0.5)   // A
        setKey(0x02, pressed: state.leftStickX > 0.5)    // D

        // Right stick → IJKL
        setKey(0x22, pressed: state.rightStickY > 0.5)   // I
        setKey(0x28, pressed: state.rightStickY < -0.5)  // K
        setKey(0x26, pressed: state.rightStickX < -0.5)  // J
        setKey(0x25, pressed: state.rightStickX > 0.5)   // L
    }

    /// Release all currently held keys.
    func releaseAll() {
        for key in heldKeys {
            postKeyEvent(key: key, down: false)
        }
        heldKeys.removeAll()
    }

    // MARK: - Private

    private func setKey(_ keyCode: CGKeyCode, pressed: Bool) {
        let wasHeld = heldKeys.contains(keyCode)

        if pressed && !wasHeld {
            postKeyEvent(key: keyCode, down: true)
            heldKeys.insert(keyCode)
        } else if !pressed && wasHeld {
            postKeyEvent(key: keyCode, down: false)
            heldKeys.remove(keyCode)
        }
    }

    private func postKeyEvent(key: CGKeyCode, down: Bool) {
        guard let event = CGEvent(
            keyboardEventSource: nil,
            virtualKey: key,
            keyDown: down
        ) else { return }
        event.post(tap: .cghidEventTap)
    }
}
