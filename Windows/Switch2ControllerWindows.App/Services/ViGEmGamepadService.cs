using Microsoft.Extensions.Logging;
using Nefarius.ViGEm.Client;
using Nefarius.ViGEm.Client.Targets;
using Nefarius.ViGEm.Client.Targets.Xbox360;
using Switch2ControllerWindows.Core.Models;

namespace Switch2ControllerWindows.App.Services;

public sealed class ViGEmGamepadService : IDisposable
{
    private readonly ILogger<ViGEmGamepadService> _logger;
    private readonly SemaphoreSlim _updateLock = new(1, 1);

    private ViGEmClient? _client;
    private IXbox360Controller? _controller;

    public event Action<byte[]>? RumbleRequested;

    public ViGEmGamepadService(ILogger<ViGEmGamepadService> logger)
    {
        _logger = logger;
    }

    public Task<bool> StartAsync()
    {
        try
        {
            _client ??= new ViGEmClient();
            _controller ??= _client.CreateXbox360Controller();
            _controller.AutoSubmitReport = false;
            _controller.FeedbackReceived += OnFeedbackReceived;
            _controller.Connect();
            _logger.LogInformation("ViGEm virtual Xbox 360 controller connected.");
            return Task.FromResult(true);
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Failed to initialize ViGEm. Ensure ViGEmBus driver is installed.");
            return Task.FromResult(false);
        }
    }

    public void Stop()
    {
        if (_controller is null)
        {
            return;
        }

        _controller.FeedbackReceived -= OnFeedbackReceived;
        _controller.Disconnect();
        _controller = null;

        _client?.Dispose();
        _client = null;
    }

    public async Task UpdateAsync(ControllerState state, CancellationToken cancellationToken = default)
    {
        if (_controller is null)
        {
            return;
        }

        _controller.SetButtonState(Xbox360Button.A, state.ButtonA);
        _controller.SetButtonState(Xbox360Button.B, state.ButtonB);
        _controller.SetButtonState(Xbox360Button.X, state.ButtonX);
        _controller.SetButtonState(Xbox360Button.Y, state.ButtonY);
        _controller.SetButtonState(Xbox360Button.LeftShoulder, state.ButtonL);
        _controller.SetButtonState(Xbox360Button.RightShoulder, state.ButtonR);
        _controller.SetButtonState(Xbox360Button.Start, state.ButtonPlus);
        _controller.SetButtonState(Xbox360Button.Back, state.ButtonMinus);
        _controller.SetButtonState(Xbox360Button.LeftThumb, state.LeftStickClick);
        _controller.SetButtonState(Xbox360Button.RightThumb, state.RightStickClick);
        _controller.SetButtonState(Xbox360Button.Guide, state.ButtonHome);

        _controller.SetButtonState(Xbox360Button.Up, state.DpadUp);
        _controller.SetButtonState(Xbox360Button.Down, state.DpadDown);
        _controller.SetButtonState(Xbox360Button.Left, state.DpadLeft);
        _controller.SetButtonState(Xbox360Button.Right, state.DpadRight);

        _controller.SetAxisValue(Xbox360Axis.LeftThumbX, ToAxisValue(state.LeftStickX));
        _controller.SetAxisValue(Xbox360Axis.LeftThumbY, ToAxisValue(-state.LeftStickY));
        _controller.SetAxisValue(Xbox360Axis.RightThumbX, ToAxisValue(state.RightStickX));
        _controller.SetAxisValue(Xbox360Axis.RightThumbY, ToAxisValue(-state.RightStickY));

        _controller.SetSliderValue(Xbox360Slider.LeftTrigger, (byte)Math.Clamp((int)(state.TriggerL * 255), 0, 255));
        _controller.SetSliderValue(Xbox360Slider.RightTrigger, (byte)Math.Clamp((int)(state.TriggerR * 255), 0, 255));

        if (state.ButtonZL)
        {
            _controller.SetSliderValue(Xbox360Slider.LeftTrigger, byte.MaxValue);
        }

        if (state.ButtonZR)
        {
            _controller.SetSliderValue(Xbox360Slider.RightTrigger, byte.MaxValue);
        }

        await _updateLock.WaitAsync(cancellationToken).ConfigureAwait(false);
        try
        {
            _controller.SubmitReport();
        }
        finally
        {
            _updateLock.Release();
        }
    }

    private void OnFeedbackReceived(object? sender, Xbox360FeedbackReceivedEventArgs e)
    {
        RumbleRequested?.Invoke(new[] { e.LargeMotor, e.SmallMotor });
    }

    private static short ToAxisValue(double value)
    {
        var scaled = (int)Math.Round(Math.Clamp(value, -1.0, 1.0) * short.MaxValue);
        return (short)Math.Clamp(scaled, short.MinValue, short.MaxValue);
    }

    public void Dispose()
    {
        Stop();
        _updateLock.Dispose();
    }
}
