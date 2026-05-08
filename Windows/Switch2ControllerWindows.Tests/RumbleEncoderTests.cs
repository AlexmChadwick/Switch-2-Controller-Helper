using Switch2ControllerWindows.Core.BLE;
using Switch2ControllerWindows.Core.Rumble;

namespace Switch2ControllerWindows.Tests;

public class RumbleEncoderTests
{
    [Fact]
    public void EncodeOutputReport_EmptyInput_ReturnsNeutral()
    {
        var encoded = RumbleEncoder.EncodeOutputReport([]);
        Assert.Equal(BleConstants.RumbleNeutral, encoded);
    }

    [Fact]
    public void EncodeOutputReport_ValidSwitchPayload_PassesThrough()
    {
        byte[] payload = [0x00, 0x41, 0x40, 0x50, 0x00, 0x21, 0x40, 0x48];

        var encoded = RumbleEncoder.EncodeOutputReport(payload);

        Assert.Equal(payload, encoded);
    }
}
