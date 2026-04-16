//  MenuBarView.swift
//  Switch 2 Controller Helper

import SwiftUI

struct MenuBarView: View {

    @Bindable var controller: AppController

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            Divider()

            HStack(spacing: 6) {
                Circle().fill(statusColor).frame(width: 8, height: 8)
                Text(controller.connectionStatus.rawValue).font(.subheadline)
            }

            if controller.connectionStatus == .connected {
                HStack(spacing: 4) {
                    Image(systemName: "antenna.radiowaves.left.and.right")
                    Text("Input reports: \(controller.inputReportCount)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if let pct = controller.batteryLevel {
                    HStack(spacing: 4) {
                        Image(systemName: batteryIcon(pct))
                        Text("\(pct)%").font(.subheadline)
                    }
                }
            }

            Divider()

            Button {
                if isActive { controller.disconnect() }
                else        { controller.connect() }
            } label: {
                Text(isActive ? "Disconnect" : "Scan for Devices")
                    .frame(maxWidth: .infinity)
            }
            .controlSize(.large)

            // ── Device List (while searching) ────────────────────
            if controller.connectionStatus == .searching {
                let named = controller.discoveredDevices.filter { !$0.name.isEmpty || $0.isNintendo }
                let total = controller.discoveredDevices.count

                if total > 0 {
                    Divider()
                    Text("\(total) devices (\(named.count) named/Nintendo)")
                        .font(.caption).foregroundStyle(.secondary)

                    if !named.isEmpty {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 2) {
                                ForEach(named) { device in
                                    deviceButton(device)
                                }
                            }
                        }
                        .frame(maxHeight: 160)
                    }
                }
            }

            Divider()

            Toggle("Virtual HID Gamepad", isOn: $controller.isVirtualHIDEnabled)
                .onChange(of: controller.isVirtualHIDEnabled) { _, _ in
                    controller.handleVirtualHIDToggle()
                }
                .font(.subheadline)

            if controller.virtualHIDActive {
                Label("Gamepad active", systemImage: "checkmark.circle.fill")
                    .font(.caption).foregroundStyle(.green)
            } else if controller.connectionStatus == .connected {
                Label("Virtual HID unavailable (entitlement needed)", systemImage: "info.circle")
                    .font(.caption2).foregroundStyle(.orange)
            }

            Toggle("Rumble / Vibration", isOn: $controller.isRumbleEnabled)
                .font(.subheadline)

            if let err = controller.errorMessage {
                Text(err).font(.caption).foregroundStyle(.orange).lineLimit(2)
            }

            Divider()

            DisclosureGroup("Log (\(controller.logMessages.count))") {
                ScrollView {
                    VStack(alignment: .leading, spacing: 1) {
                        ForEach(
                            Array(controller.logMessages.suffix(80).enumerated()),
                            id: \.offset
                        ) { _, msg in
                            Text(msg)
                                .font(.system(size: 9, design: .monospaced))
                                .textSelection(.enabled)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 200)
            }
            .font(.subheadline)

            Divider()
            Button("Quit") { NSApplication.shared.terminate(nil) }
        }
        .padding()
        .frame(width: 340)
    }

    @ViewBuilder
    private func deviceButton(_ device: DiscoveredPeripheral) -> some View {
        Button {
            controller.connectToDevice(device)
        } label: {
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: device.isNintendo ? "gamecontroller.fill" : "antenna.radiowaves.left.and.right")
                    .foregroundStyle(device.isNintendo ? .green : .secondary)
                    .font(.caption)
                VStack(alignment: .leading, spacing: 1) {
                    Text(device.displayName)
                        .font(.caption)
                        .fontWeight(device.isNintendo ? .bold : .regular)
                    if !device.manufacturerHex.isEmpty {
                        Text("Mfg: " + device.manufacturerHex.prefix(30))
                            .font(.system(size: 8, design: .monospaced))
                            .foregroundStyle(device.isNintendo ? .green : .secondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
                Text("\(device.rssi)")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 2)
            .padding(.horizontal, 4)
            .background(
                RoundedRectangle(cornerRadius: 4)
                    .fill(device.isNintendo ? Color.green.opacity(0.1) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var isActive: Bool {
        [.connected, .searching, .connecting].contains(controller.connectionStatus)
    }

    private var statusColor: Color {
        switch controller.connectionStatus {
        case .connected:              return .green
        case .searching, .connecting: return .yellow
        case .error:                  return .red
        case .disconnected:           return .gray
        }
    }

    private var header: some View {
        HStack {
            Image(systemName: "gamecontroller.fill").foregroundStyle(statusColor)
            Text("Switch2Bridge").font(.headline)
            Spacer()
            Text("v2.0").font(.caption2).foregroundStyle(.secondary)
        }
    }

    private func batteryIcon(_ level: Int) -> String {
        switch level {
        case 0..<13:  return "battery.0percent"
        case 13..<38: return "battery.25percent"
        case 38..<63: return "battery.50percent"
        case 63..<88: return "battery.75percent"
        default:      return "battery.100percent"
        }
    }
}
