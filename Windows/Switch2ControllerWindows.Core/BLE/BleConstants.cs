namespace Switch2ControllerWindows.Core.BLE;

public static class BleConstants
{
    public static readonly Guid NintendoServiceUuid = Guid.Parse("AB7DE9BE-89FE-49AD-828F-118F09DF7FD0");
    public static readonly Guid PairingServiceUuid = Guid.Parse("00C5AF5D-1964-4E30-8F51-1956F96BD280");

    public static readonly Guid InputCharacteristicUuid = Guid.Parse("AB7DE9BE-89FE-49AD-828F-118F09DF7FD2");
    public static readonly Guid InitWriteCharacteristicUuid = Guid.Parse("649D4AC9-8EB7-4E6C-AF44-1EA54FE5F005");
    public static readonly Guid OutputCharacteristicUuid = Guid.Parse("CC483F51-9258-427D-A939-630C31F72B05");

    public static readonly byte[] InitCommand1 =
    {
        0x0C, 0x91, 0x01, 0x02, 0x00, 0x04,
        0x00, 0x00, 0xFF, 0x00, 0x00, 0x00
    };

    public static readonly byte[] InitCommand2 =
    {
        0x0C, 0x91, 0x01, 0x04, 0x00, 0x04,
        0x00, 0x00, 0xFF, 0x00, 0x00, 0x00
    };

    public static readonly string[] ControllerNamePatterns =
    {
        "Pro Controller",
        "Nintendo Switch 2",
        "Switch2 Pro",
        "Joy-Con",
        "NSO GameCube",
        "HAC",
        "NIN"
    };

    public static readonly byte[] RumbleNeutral =
    {
        0x00, 0x01, 0x40, 0x40,
        0x00, 0x01, 0x40, 0x40
    };

    public const byte OutputRumbleOnly = 0x10;

    public static bool IsNintendoManufacturerData(ReadOnlySpan<byte> manufacturerData)
    {
        if (manufacturerData.Length >= 2 && manufacturerData[0] == 0x7E && manufacturerData[1] == 0x05)
        {
            return true;
        }

        return manufacturerData.Length >= 7 && manufacturerData[5] == 0x7E && manufacturerData[6] == 0x05;
    }
}
