//  BLEConstants.swift
//  Switch 2 Controller Helper
//
//  Corrected constants based on actual device discovery logs.

import CoreBluetooth

enum BLEConstants {

    // MARK: - Service UUIDs (from actual device logs)

    /// The primary Nintendo GATT service for input/output.
    static let nintendoServiceUUID = CBUUID(string: "AB7DE9BE-89FE-49AD-828F-118F09DF7FD0")

    /// The pairing/configuration service — do NOT use for I/O.
    static let pairingServiceUUID  = CBUUID(string: "00C5AF5D-1964-4E30-8F51-1956F96BD280")

    // Specific characteristic UUIDs (from Joycon2forMac)
    static let inputCharUUID = CBUUID(string: "AB7DE9BE-89FE-49AD-828F-118F09DF7FD2")
    static let initWriteCharUUID = CBUUID(string: "649D4AC9-8EB7-4E6C-AF44-1EA54FE5F005")
    static let outputCharUUID = CBUUID(string: "CC483F51-9258-427D-A939-630C31F72B05")

    // Init commands — enable full data streaming
    // Sent to F005 after connection established
    static let initCommand1: [UInt8] = [
        0x0C, 0x91, 0x01, 0x02, 0x00, 0x04,
        0x00, 0x00, 0xFF, 0x00, 0x00, 0x00
    ]
    static let initCommand2: [UInt8] = [
        0x0C, 0x91, 0x01, 0x04, 0x00, 0x04,
        0x00, 0x00, 0xFF, 0x00, 0x00, 0x00
    ]

    // MARK: - Controller Name Patterns

    static let controllerNamePatterns: [String] = [
        "Pro Controller",
        "Nintendo Switch 2",
        "Switch2 Pro",
        "Joy-Con",
        "NSO GameCube",
        "HAC",
        "NIN"
    ]

    // MARK: - Nintendo Manufacturer ID Detection

    /// Nintendo's company ID (0x057E) appears at byte offset 5 in the
    /// Switch 2's manufacturer data, NOT at offset 0.
    /// Format: [53 05] [01] [00] [03] [7E 05] ...
    ///          ^^^^^^              ^^^^^^
    ///          BLE company ID      Nintendo ID (LE)
    static func isNintendoDevice(_ mfgData: Data) -> Bool {
        // Check at offset 0 (standard position)
        if mfgData.count >= 2 &&
           mfgData[mfgData.startIndex] == 0x7E &&
           mfgData[mfgData.startIndex + 1] == 0x05 {
            return true
        }
        // Check at offset 5 (Switch 2 position)
        if mfgData.count >= 7 &&
           mfgData[mfgData.startIndex + 5] == 0x7E &&
           mfgData[mfgData.startIndex + 6] == 0x05 {
            return true
        }
        return false
    }

    // MARK: - Input Report

    static let minimumReportLength: Int = 11
    static let batteryMask: UInt8       = 0xE0
    static let batteryShift: Int        = 5

    // MARK: - Output Report IDs (Switch 1 — NOT confirmed for Switch 2)

    static let outputRumbleOnly: UInt8    = 0x10
    static let outputRumbleSubcmd: UInt8  = 0x01
    static let subcmdEnableVibration: UInt8 = 0x48
    static let subcmdSetPlayerLights: UInt8 = 0x30

    static let rumbleNeutral: [UInt8] = [0x00, 0x01, 0x40, 0x40,
                                         0x00, 0x01, 0x40, 0x40]
}
