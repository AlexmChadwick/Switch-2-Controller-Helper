using Switch2ControllerWindows.Core.Models;

namespace Switch2ControllerWindows.Core.Parsing;

public static class InputParser
{
    private const double Deadzone = 100.0;
    private const double StickCenter = 2048.0;
    private const double StickMax = 2048.0;

    public static ControllerState? Parse(ReadOnlySpan<byte> data)
    {
        if (data.Length < 16)
        {
            return null;
        }

        var state = ControllerState.Neutral;

        // Ported from InputParser.parseButtons(bytes, &state) in Swift InputParser.swift.
        ParseButtons(data, ref state);

        if (data.Length >= 112)
        {
            // C0F9 extended layout.
            ParseSticks(data, 5, 8, ref state);
        }
        else if (data.Length >= 63)
        {
            if (data[11] == 0x30)
            {
                // C0F8 compact layout.
                ParseSticks(data, 5, 8, ref state);
            }
            else
            {
                // 7FD2 full layout + analog triggers.
                ParseSticks(data, 10, 13, ref state);
                state = state with
                {
                    TriggerL = data[5] / 255.0,
                    TriggerR = data[6] / 255.0
                };
            }
        }
        else
        {
            ParseSticks(data, 10, 13, ref state);
        }

        if (data.Length >= 60 && data[11] != 0x30)
        {
            ParseMotion(data, ref state);
        }

        return state;
    }

    private static void ParseButtons(ReadOnlySpan<byte> bytes, ref ControllerState state)
    {
        if (bytes.Length < 5)
        {
            return;
        }

        var b0 = bytes[2];
        var b1 = bytes[3];
        var b2 = bytes[4];

        state = state with
        {
            ButtonB = (b0 & 0x01) != 0,
            ButtonA = (b0 & 0x02) != 0,
            ButtonY = (b0 & 0x04) != 0,
            ButtonX = (b0 & 0x08) != 0,
            ButtonR = (b0 & 0x10) != 0,
            ButtonZR = (b0 & 0x20) != 0,
            ButtonPlus = (b0 & 0x40) != 0,
            RightStickClick = (b0 & 0x80) != 0,

            DpadDown = (b1 & 0x01) != 0,
            DpadRight = (b1 & 0x02) != 0,
            DpadLeft = (b1 & 0x04) != 0,
            DpadUp = (b1 & 0x08) != 0,
            ButtonL = (b1 & 0x10) != 0,
            ButtonZL = (b1 & 0x20) != 0,
            ButtonMinus = (b1 & 0x40) != 0,
            LeftStickClick = (b1 & 0x80) != 0,

            ButtonHome = (b2 & 0x01) != 0,
            ButtonCapture = (b2 & 0x02) != 0,
            ButtonChat = (b2 & 0x10) != 0
        };
    }

    private static void ParseSticks(ReadOnlySpan<byte> bytes, int leftOffset, int rightOffset, ref ControllerState state)
    {
        if (bytes.Length <= rightOffset + 2)
        {
            return;
        }

        var lx = (ushort)(bytes[leftOffset] | ((bytes[leftOffset + 1] & 0x0F) << 8));
        var ly = (ushort)((bytes[leftOffset + 1] >> 4) | (bytes[leftOffset + 2] << 4));
        var rx = (ushort)(bytes[rightOffset] | ((bytes[rightOffset + 1] & 0x0F) << 8));
        var ry = (ushort)((bytes[rightOffset + 1] >> 4) | (bytes[rightOffset + 2] << 4));

        state = state with
        {
            RawLeftStickX = lx,
            RawLeftStickY = ly,
            RawRightStickX = rx,
            RawRightStickY = ry,
            LeftStickX = Normalize(lx),
            LeftStickY = Normalize(ly),
            RightStickX = Normalize(rx),
            RightStickY = Normalize(ry)
        };
    }

    private static void ParseMotion(ReadOnlySpan<byte> bytes, ref ControllerState state)
    {
        state = state with
        {
            AccelX = Int16LE(bytes, 48),
            AccelY = Int16LE(bytes, 50),
            AccelZ = Int16LE(bytes, 52),
            GyroX = Int16LE(bytes, 54),
            GyroY = Int16LE(bytes, 56),
            GyroZ = Int16LE(bytes, 58)
        };
    }

    private static short Int16LE(ReadOnlySpan<byte> bytes, int offset)
        => unchecked((short)(bytes[offset] | (bytes[offset + 1] << 8)));

    private static double Normalize(double raw)
    {
        var centered = raw - StickCenter;
        if (Math.Abs(centered) < Deadzone)
        {
            return 0.0;
        }

        var adjusted = centered > 0
            ? (centered - Deadzone) / (StickMax - Deadzone)
            : (centered + Deadzone) / (StickMax - Deadzone);

        return Math.Clamp(adjusted, -1.0, 1.0);
    }
}
