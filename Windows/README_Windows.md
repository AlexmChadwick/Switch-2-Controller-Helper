# Switch 2 Controller Helper (Windows / .NET 8)

Production-ready Windows port of the macOS helper app. This implementation connects a Nintendo Switch 2 Pro Controller over BLE and exposes it as a virtual Xbox 360 controller through ViGEm for broad game compatibility (Steam, Xbox app, emulators, ROG Ally, handheld PCs, desktop rigs).

## Project Layout

- `Switch2ControllerWindows.sln`
- `Switch2ControllerWindows.Core/`
  - Protocol constants, input parser port, rumble encoder, shared models
- `Switch2ControllerWindows.App/`
  - BLE service (`Windows.Devices.Bluetooth`)
  - ViGEm wrapper (virtual Xbox controller)
  - Keyboard fallback and console UI
- `Switch2ControllerWindows.Tests/`
  - Parser + rumble encoder focused tests

## Prerequisites

1. **Windows 10/11** with Bluetooth LE adapter
2. **.NET 8 SDK**
3. **ViGEmBus driver** (required for virtual Xbox controller)
   - Official releases: https://github.com/nefarius/ViGEmBus/releases
   - Install latest signed `.msi`, then reboot if prompted
4. Pair the Switch 2 controller in Windows Bluetooth settings (if not already paired)

## Build and Run

```powershell
cd Windows
dotnet restore Switch2ControllerWindows.sln
dotnet build Switch2ControllerWindows.sln -c Release
dotnet run --project .\Switch2ControllerWindows.App\Switch2ControllerWindows.App.csproj
```

Console commands while running:

- `k` → toggle keyboard fallback mode
- `d` → print live stick/trigger/IMU debug values
- `q` → quit cleanly

## What’s Implemented

- BLE scan/discovery, Nintendo service filtering, notify subscriptions
- Robust reconnect path after disconnect/sleep
- Input parsing parity with Swift offsets and bitmasks:
  - 63-byte and 112-byte report formats
  - 12-bit sticks, face/shoulder/system buttons, triggers, IMU
- ViGEm virtual Xbox controller real-time mapping
- Rumble feedback loop: game -> ViGEm feedback -> Switch HD rumble encoding -> BLE output write
- Battery notification support (standard battery service when exposed)
- Optional keyboard fallback mode

## ROG Ally / Handheld Notes

- Run from **plugged-in power mode** when possible for lowest scheduling latency.
- Disable aggressive Bluetooth power saving in Device Manager if you see random disconnects.
- If Armoury Crate or another mapper is active, disable overlapping controller remapping layers.

## Custom Windows PC Notes

- Prefer onboard/Bluetooth 5+ adapters over older USB dongles for lower packet loss.
- If multiple adapters exist, disable unused adapters to avoid Windows picking the wrong one.
- Keep firmware/drivers up to date for motherboard Bluetooth chipset.

## Travel Usage (Delta flights / Hilton hotel sessions)

- Before travel, fully pair and test once at home so device trust records exist.
- On battery-powered handhelds/laptops, keep BLE and Wi-Fi from entering deep power-save.
- If connection fails in crowded RF environments, restart scan and keep controller within 1 meter.

## Troubleshooting

### ViGEm controller does not appear

- Confirm ViGEmBus is installed in Device Manager.
- Reinstall the signed ViGEmBus package as Administrator.
- Reboot after installation/update.

### App says connected but no input in games

- Verify game is reading **Xbox 360 Controller** (joy.cpl).
- Ensure no other input remapper is consuming controller input.
- Use `d` command to confirm live state updates from BLE.

### BLE connect failures / disconnect loops

- Remove and re-pair controller in Windows Bluetooth settings.
- Ensure controller is in pairing mode (SYNC button hold).
- Move away from USB 3.0 hubs or crowded 2.4GHz sources.

### Terminal readiness / run errors

- Use **Windows Terminal** or **PowerShell 7+**.
- If execution fails after package restore, run `dotnet clean` then `dotnet build`.
- On corporate devices, security policy may block driver install; request local admin approval.

## Extensibility

The solution is split so protocol/core parsing is isolated from Windows transport and output layers. This keeps future additions straightforward:

- USB wired transport module
- WinUI front-end
- Multi-controller session management
- IMU passthrough into custom motion pipeline
