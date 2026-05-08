using Switch2ControllerWindows.Core.Parsing;

namespace Switch2ControllerWindows.Tests;

public class InputParserTests
{
    [Fact]
    public void Parse_Full63ByteReport_ParsesButtonsSticksTriggersAndImu()
    {
        var report = new byte[63];
        report[2] = 0b1110_1011; // B,A,Y,+,RS,ZR,R
        report[3] = 0b1111_1111; // all byte-3 buttons
        report[4] = 0b0001_0011; // home,capture,chat

        report[5] = 128;
        report[6] = 255;

        WriteStick(report, 10, x: 3072, y: 1024);
        WriteStick(report, 13, x: 2560, y: 1536);

        WriteInt16(report, 48, 1000);
        WriteInt16(report, 50, -1000);
        WriteInt16(report, 52, 2000);
        WriteInt16(report, 54, -2000);
        WriteInt16(report, 56, 1500);
        WriteInt16(report, 58, -1500);

        var parsed = InputParser.Parse(report);

        Assert.NotNull(parsed);
        var state = parsed!.Value;
        Assert.True(state.ButtonA);
        Assert.True(state.ButtonB);
        Assert.True(state.ButtonX);
        Assert.True(state.DpadUp);
        Assert.True(state.ButtonPlus);
        Assert.True(state.LeftStickClick);
        Assert.True(state.RightStickClick);
        Assert.True(state.ButtonHome);
        Assert.True(state.ButtonCapture);
        Assert.True(state.ButtonChat);

        Assert.Equal(3072, state.RawLeftStickX);
        Assert.Equal(1024, state.RawLeftStickY);
        Assert.Equal(2560, state.RawRightStickX);
        Assert.Equal(1536, state.RawRightStickY);

        Assert.Equal(128 / 255.0, state.TriggerL, 3);
        Assert.Equal(1.0, state.TriggerR, 3);

        Assert.Equal((short)1000, state.AccelX);
        Assert.Equal((short)-1000, state.AccelY);
        Assert.Equal((short)2000, state.AccelZ);
        Assert.Equal((short)-2000, state.GyroX);
        Assert.Equal((short)1500, state.GyroY);
        Assert.Equal((short)-1500, state.GyroZ);
    }

    [Fact]
    public void Parse_Compact63ByteReport_UsesCompactStickOffsets()
    {
        var report = new byte[63];
        report[11] = 0x30;
        WriteStick(report, 5, x: 2048, y: 2048);
        WriteStick(report, 8, x: 4095, y: 0);

        var parsed = InputParser.Parse(report);

        Assert.NotNull(parsed);
        var state = parsed!.Value;
        Assert.Equal((ushort)2048, state.RawLeftStickX);
        Assert.Equal((ushort)2048, state.RawLeftStickY);
        Assert.Equal((ushort)4095, state.RawRightStickX);
        Assert.Equal((ushort)0, state.RawRightStickY);
        Assert.Equal(0, state.TriggerL);
        Assert.Equal(0, state.TriggerR);
    }

    private static void WriteStick(byte[] buffer, int offset, ushort x, ushort y)
    {
        buffer[offset] = (byte)(x & 0xFF);
        buffer[offset + 1] = (byte)(((x >> 8) & 0x0F) | ((y & 0x0F) << 4));
        buffer[offset + 2] = (byte)((y >> 4) & 0xFF);
    }

    private static void WriteInt16(byte[] buffer, int offset, short value)
    {
        buffer[offset] = (byte)(value & 0xFF);
        buffer[offset + 1] = (byte)((value >> 8) & 0xFF);
    }
}
