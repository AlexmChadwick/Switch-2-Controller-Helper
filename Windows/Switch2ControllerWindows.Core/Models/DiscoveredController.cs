namespace Switch2ControllerWindows.Core.Models;

public sealed record DiscoveredController(
    ulong BluetoothAddress,
    string Name,
    short Rssi,
    bool IsNintendo,
    string ManufacturerHex,
    IReadOnlyList<Guid> ServiceUuids)
{
    public string DisplayName => string.IsNullOrWhiteSpace(Name)
        ? $"Unnamed-{BluetoothAddress:X}"
        : Name;
}
