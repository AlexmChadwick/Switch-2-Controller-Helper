//  HIDVirtualDeviceManager.swift
//  Switch 2 Controller Helper
//
//  Creates and manages a CoreHID.HIDVirtualDevice spoofing a
//  Nintendo Switch Pro Controller (VID 0x057E / PID 0x2009).
//
//  ## Key API facts (macOS 15+)
//
//  - HIDVirtualDevice is an **actor**.
//  - activate(delegate:) registers the delegate AND makes the device
//    visible to the system.  There is NO deactivate() — release the
//    reference to tear down.
//  - dispatchInputReport(data:timestamp:) is **async throws** and
//    requires a SuspendingClock.Instant timestamp.
//  - HIDVirtualDeviceDelegate requires **two** async throws methods:
//      • receivedSetReportRequestOfType  (games → device, e.g. rumble)
//      • receivedGetReportRequestOfType  (games polling for state)
//
//  ## Requirements
//  - macOS 15.0+
//  - com.apple.developer.hid.virtual.device entitlement

import Foundation
import CoreHID
import os

// MARK: - HID Virtual Device Manager

actor HIDVirtualDeviceManager: HIDVirtualDeviceDelegate {

    // MARK: Errors

    enum DeviceError: LocalizedError {
        case unsupportedOS
        case creationFailed(String)
        case notActive

        var errorDescription: String? {
            switch self {
            case .unsupportedOS:
                return "Virtual HID requires macOS 15.0+."
            case .creationFailed(let msg):
                return "Virtual device creation failed: \(msg)"
            case .notActive:
                return "Virtual device is not active."
            }
        }
    }

    // MARK: Properties

    private let logger = Logger(subsystem: "com.switch2bridge.driver",
                                category: "HID")

    private(set) var isActive: Bool = false
    private var device: HIDVirtualDevice?

    /// Callback invoked when a game sends an output report (rumble).
    /// Set once during setup by AppController.
    private var rumbleCallback: (@Sendable (Data) -> Void)?

    // MARK: Configuration

    /// Register the closure that forwards rumble data from games to the
    /// physical controller over BLE.
    func setRumbleCallback(_ callback: @escaping @Sendable (Data) -> Void) {
        self.rumbleCallback = callback
    }

    // MARK: Lifecycle

    /// Create, configure, and activate the virtual HID device.
    ///
    /// After this returns the device is visible in
    /// **System Settings → Game Controllers** as "Pro Controller".
    func createDevice() async throws {
        // Tear down any existing device first.
        await destroyDevice()

        guard #available(macOS 15.0, *) else {
            throw DeviceError.unsupportedOS
        }

        logger.info("Creating virtual HID device with rumble support…")

        do {
            // ── Build Properties ─────────────────────────────────
            //
            // vendorID and productID are **required** init parameters.
            // manufacturer / product are set afterward (they are var
            // properties on the struct).
            //
            // If your SDK version includes manufacturer and product in
            // the memberwise init, move them into the init call:
            //
            //   HIDVirtualDevice.Properties(
            //       descriptor: …, vendorID: …, productID: …,
            //       manufacturer: "…", product: "…"
            //   )
            let props = HIDVirtualDevice.Properties(
                descriptor: HIDDescriptor.gamepadDescriptor,
                vendorID: 0x057E,
                productID: 0x2009,
                product: "Pro Controller",
                manufacturer: "Nintendo Co., Ltd."
            )

            // ── Create Device ────────────────────────────────────
            // init? is failable — returns nil on invalid descriptor
            // or missing entitlement.
            guard let dev = HIDVirtualDevice(properties: props) else {
                throw DeviceError.creationFailed(
                    "HIDVirtualDevice(properties:) returned nil. "
                    + "Verify the com.apple.developer.hid.virtual.device "
                    + "entitlement and the HID descriptor.")
            }

            // ── Activate ─────────────────────────────────────────
            // activate(delegate:) makes the device appear to the
            // system and starts delivering output reports (rumble)
            // to the delegate.
            //
            // There is NO deactivate() — releasing `device` tears
            // down the virtual device automatically.
            await dev.activate(delegate: self)

            self.device   = dev
            self.isActive = true
            logger.info("Virtual HID device active (0x057E:0x2009) with rumble")

        } catch let error as DeviceError {
            throw error
        } catch {
            logger.error("Creation failed: \(error.localizedDescription)")
            throw DeviceError.creationFailed(error.localizedDescription)
        }
    }

    /// Send a neutral report and release the virtual device.
    func destroyDevice() async {
        guard let dev = device else { return }

        // Best-effort neutral report so the system sees all buttons
        // released before the device disappears.
        let neutral = ReportPacker.pack(state: .neutral)
        try? await dev.dispatchInputReport(
            data: neutral,
            timestamp: SuspendingClock().now
        )

        // Release the reference — this deactivates the virtual device.
        // CoreHID has no explicit deactivate() method.
        device   = nil
        isActive = false
        logger.info("Virtual HID device destroyed")
    }

    // MARK: Input Report Dispatch

    /// Pack a ControllerState into a HID input report and dispatch it
    /// to the system.  Called on the hot path at 60–120 Hz.
    func sendReport(state: ControllerState) async throws {
        guard let dev = device, isActive else { return }
        let data = ReportPacker.pack(state: state)
        try await dev.dispatchInputReport(
            data: data,
            timestamp: SuspendingClock().now
        )
    }

    /// Dispatch a neutral (all-released, centered) input report.
    func sendNeutralReport() async throws {
        try await sendReport(state: .neutral)
    }

    // MARK: - HIDVirtualDeviceDelegate Conformance

    /// Called when a game or the system sends a **Set Report** to the
    /// virtual device (e.g., rumble / force-feedback output reports).
    ///
    /// Our HID descriptor defines an 8-byte vendor-defined OUTPUT
    /// report.  Steam, emulators, and GCController use this to push
    /// rumble commands.
    ///
    /// We forward the raw data through `rumbleCallback`, which
    /// ultimately reaches RumbleEncoder → BLEClient.sendRumble().
    nonisolated func hidVirtualDevice(
        _ device: HIDVirtualDevice,
        receivedSetReportRequestOfType type: HIDReportType,
        id: HIDReportID?,
        data: Data
    ) async throws {
        guard type == .output else { return }
        // Hop into actor isolation to access rumbleCallback.
        await _handleOutputReport(data)
    }

    /// Called when a game or the system sends a **Get Report** request
    /// (polling for the latest state).
    ///
    /// We return a neutral input report.  Most games use input
    /// notifications instead, so this is rarely called.
    nonisolated func hidVirtualDevice(
        _ device: HIDVirtualDevice,
        receivedGetReportRequestOfType type: HIDReportType,
        id: HIDReportID?,
        maxSize: Int
    ) async throws -> Data {
        return ReportPacker.pack(state: .neutral)
    }

    // MARK: Private Helpers

    /// Actor-isolated trampoline for the set-report delegate callback.
    private func _handleOutputReport(_ data: Data) {
        logger.debug("Received output report (\(data.count) bytes)")
        rumbleCallback?(data)
    }
}
