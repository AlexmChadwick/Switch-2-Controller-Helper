using System.Runtime.InteropServices;
using Switch2ControllerWindows.Core.Models;

namespace Switch2ControllerWindows.App.Services;

public sealed class KeyboardFallbackService
{
    private readonly HashSet<ushort> _heldKeys = [];

    public bool Enabled { get; set; }

    public void Update(ControllerState state)
    {
        if (!Enabled)
        {
            ReleaseAll();
            return;
        }

        SetKey(0x58, state.ButtonA); // X
        SetKey(0x5A, state.ButtonB); // Z
        SetKey(0x53, state.ButtonX); // S
        SetKey(0x41, state.ButtonY); // A
        SetKey(0x26, state.DpadUp);
        SetKey(0x28, state.DpadDown);
        SetKey(0x25, state.DpadLeft);
        SetKey(0x27, state.DpadRight);

        SetKey(0x51, state.ButtonL); // Q
        SetKey(0x45, state.ButtonR); // E
        SetKey(0x56, state.ButtonZL); // V
        SetKey(0x46, state.ButtonZR); // F
        SetKey(0x0D, state.ButtonPlus); // Enter
        SetKey(0x09, state.ButtonMinus); // Tab
        SetKey(0x1B, state.ButtonHome); // Escape
        SetKey(0x20, state.ButtonCapture); // Space
    }

    public void ReleaseAll()
    {
        foreach (var key in _heldKeys.ToArray())
        {
            SendKey(key, false);
            _heldKeys.Remove(key);
        }
    }

    private void SetKey(ushort keyCode, bool pressed)
    {
        var held = _heldKeys.Contains(keyCode);
        if (pressed && !held)
        {
            SendKey(keyCode, true);
            _heldKeys.Add(keyCode);
        }
        else if (!pressed && held)
        {
            SendKey(keyCode, false);
            _heldKeys.Remove(keyCode);
        }
    }

    private static void SendKey(ushort keyCode, bool keyDown)
    {
        var input = new INPUT
        {
            type = 1,
            U = new InputUnion
            {
                ki = new KEYBDINPUT
                {
                    wVk = keyCode,
                    wScan = 0,
                    dwFlags = keyDown ? 0u : 0x0002u,
                    dwExtraInfo = IntPtr.Zero,
                    time = 0
                }
            }
        };

        SendInput(1, [input], Marshal.SizeOf<INPUT>());
    }

    [DllImport("user32.dll", SetLastError = true)]
    private static extern uint SendInput(uint nInputs, INPUT[] pInputs, int cbSize);

    [StructLayout(LayoutKind.Sequential)]
    private struct INPUT
    {
        public uint type;
        public InputUnion U;
    }

    [StructLayout(LayoutKind.Explicit)]
    private struct InputUnion
    {
        [FieldOffset(0)]
        public KEYBDINPUT ki;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct KEYBDINPUT
    {
        public ushort wVk;
        public ushort wScan;
        public uint dwFlags;
        public uint time;
        public IntPtr dwExtraInfo;
    }
}
