namespace Switch2ControllerWindows.Core.Models;

public record struct ControllerState
{
    public bool ButtonA { get; init; }
    public bool ButtonB { get; init; }
    public bool ButtonX { get; init; }
    public bool ButtonY { get; init; }

    public bool DpadUp { get; init; }
    public bool DpadDown { get; init; }
    public bool DpadLeft { get; init; }
    public bool DpadRight { get; init; }

    public bool ButtonL { get; init; }
    public bool ButtonR { get; init; }
    public bool ButtonZL { get; init; }
    public bool ButtonZR { get; init; }

    public bool LeftStickClick { get; init; }
    public bool RightStickClick { get; init; }

    public bool ButtonPlus { get; init; }
    public bool ButtonMinus { get; init; }
    public bool ButtonHome { get; init; }
    public bool ButtonCapture { get; init; }
    public bool ButtonChat { get; init; }

    public double LeftStickX { get; init; }
    public double LeftStickY { get; init; }
    public double RightStickX { get; init; }
    public double RightStickY { get; init; }

    public double TriggerL { get; init; }
    public double TriggerR { get; init; }
    public int? BatteryLevel { get; init; }

    public ushort RawLeftStickX { get; init; }
    public ushort RawLeftStickY { get; init; }
    public ushort RawRightStickX { get; init; }
    public ushort RawRightStickY { get; init; }

    public short AccelX { get; init; }
    public short AccelY { get; init; }
    public short AccelZ { get; init; }
    public short GyroX { get; init; }
    public short GyroY { get; init; }
    public short GyroZ { get; init; }

    public bool AnyButtonPressed =>
        ButtonA || ButtonB || ButtonX || ButtonY ||
        DpadUp || DpadDown || DpadLeft || DpadRight ||
        ButtonL || ButtonR || ButtonZL || ButtonZR ||
        LeftStickClick || RightStickClick ||
        ButtonPlus || ButtonMinus || ButtonHome ||
        ButtonCapture || ButtonChat;

    public byte HatSwitch => (DpadUp, DpadRight, DpadDown, DpadLeft) switch
    {
        (true, false, false, false) => 0,
        (true, true, false, false) => 1,
        (false, true, false, false) => 2,
        (false, true, true, false) => 3,
        (false, false, true, false) => 4,
        (false, false, true, true) => 5,
        (false, false, false, true) => 6,
        (true, false, false, true) => 7,
        _ => 0x0F
    };

    public static ControllerState Neutral => new()
    {
        RawLeftStickX = 2048,
        RawLeftStickY = 2048,
        RawRightStickX = 2048,
        RawRightStickY = 2048
    };

    public IReadOnlyList<string> PressedButtons
    {
        get
        {
            var result = new List<string>(19);
            if (ButtonA) result.Add("A");
            if (ButtonB) result.Add("B");
            if (ButtonX) result.Add("X");
            if (ButtonY) result.Add("Y");
            if (DpadUp) result.Add("↑");
            if (DpadDown) result.Add("↓");
            if (DpadLeft) result.Add("←");
            if (DpadRight) result.Add("→");
            if (ButtonL) result.Add("L");
            if (ButtonR) result.Add("R");
            if (ButtonZL) result.Add("ZL");
            if (ButtonZR) result.Add("ZR");
            if (LeftStickClick) result.Add("LS");
            if (RightStickClick) result.Add("RS");
            if (ButtonPlus) result.Add("+");
            if (ButtonMinus) result.Add("-");
            if (ButtonHome) result.Add("Home");
            if (ButtonCapture) result.Add("Capture");
            if (ButtonChat) result.Add("Chat");
            return result;
        }
    }
}
