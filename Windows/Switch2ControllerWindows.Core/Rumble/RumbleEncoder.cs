using Switch2ControllerWindows.Core.BLE;

namespace Switch2ControllerWindows.Core.Rumble;

public static class RumbleEncoder
{
    private const byte HfFreqByte0 = 0x00;
    private const byte HfFreqBit = 0x01;
    private const byte LfFreqByte = 0x40;

    private const byte HfAmpMax = 0xC8;
    private const byte LfAmpMin = 0x40;
    private const byte LfAmpMax = 0x72;

    public static byte[] EncodeOutputReport(ReadOnlySpan<byte> outputReportData)
    {
        if (outputReportData.IsEmpty)
        {
            return BleConstants.RumbleNeutral.ToArray();
        }

        if (outputReportData.Length >= 8 && LooksLikeSwitchRumble(outputReportData))
        {
            return outputReportData[..8].ToArray();
        }

        var left = outputReportData[0];
        var right = outputReportData.Length > 1 ? outputReportData[1] : (byte)0;

        var output = new byte[8];
        EncodeMotor(left, output, 0);
        EncodeMotor(right, output, 4);
        return output;
    }

    public static byte[] Encode(float leftAmplitude, float rightAmplitude)
    {
        var left = (byte)Math.Clamp((int)(Math.Clamp(leftAmplitude, 0f, 1f) * 255f), 0, 255);
        var right = (byte)Math.Clamp((int)(Math.Clamp(rightAmplitude, 0f, 1f) * 255f), 0, 255);
        return EncodeOutputReport(new[] { left, right });
    }

    private static void EncodeMotor(byte amplitude, byte[] buffer, int offset)
    {
        if (amplitude == 0)
        {
            buffer[offset] = HfFreqByte0;
            buffer[offset + 1] = HfFreqBit;
            buffer[offset + 2] = LfFreqByte;
            buffer[offset + 3] = LfAmpMin;
            return;
        }

        var fraction = amplitude / 255f;
        var hfRaw = (byte)Math.Clamp((int)(fraction * HfAmpMax), 0, HfAmpMax);
        var hfAmp = (byte)(hfRaw & 0xFE);

        var lfRange = LfAmpMax - LfAmpMin;
        var lfAmp = (byte)Math.Clamp((int)(LfAmpMin + (fraction * lfRange)), LfAmpMin, LfAmpMax);

        buffer[offset] = HfFreqByte0;
        buffer[offset + 1] = (byte)(HfFreqBit | hfAmp);
        buffer[offset + 2] = LfFreqByte;
        buffer[offset + 3] = lfAmp;
    }

    private static bool LooksLikeSwitchRumble(ReadOnlySpan<byte> buffer)
    {
        static bool MotorPlausible(ReadOnlySpan<byte> payload, int offset)
        {
            var lfAmp = payload[offset + 3];
            return (lfAmp >= LfAmpMin && lfAmp <= 0x80) || lfAmp == 0x00;
        }

        return MotorPlausible(buffer, 0) && MotorPlausible(buffer, 4);
    }
}
