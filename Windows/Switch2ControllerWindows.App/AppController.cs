using System.Collections.Concurrent;
using Microsoft.Extensions.Logging;
using Switch2ControllerWindows.App.Services;
using Switch2ControllerWindows.Core.Models;
using Switch2ControllerWindows.Core.Parsing;
using Switch2ControllerWindows.Core.Rumble;

namespace Switch2ControllerWindows.App;

public sealed class AppController : IAsyncDisposable
{
    private readonly BleService _bleService;
    private readonly ViGEmGamepadService _viGEm;
    private readonly KeyboardFallbackService _keyboardFallback;
    private readonly ILogger<AppController> _logger;
    private readonly ConcurrentQueue<byte[]> _inputQueue = new();
    private readonly SemaphoreSlim _inputSignal = new(0);

    private CancellationTokenSource? _processCts;
    private Task? _processTask;

    public ConnectionStatus Status { get; private set; } = ConnectionStatus.Disconnected;
    public int? BatteryLevel { get; private set; }
    public ControllerState LastState { get; private set; } = ControllerState.Neutral;

    public event Action<ConnectionStatus>? StatusChanged;
    public event Action<int?>? BatteryLevelChanged;
    public event Action<ControllerState>? StateUpdated;

    public AppController(BleService bleService, ViGEmGamepadService viGEm, KeyboardFallbackService keyboardFallback, ILogger<AppController> logger)
    {
        _bleService = bleService;
        _viGEm = viGEm;
        _keyboardFallback = keyboardFallback;
        _logger = logger;

        _bleService.StatusChanged += OnBleStatusChanged;
        _bleService.DeviceDiscovered += controller => _logger.LogDebug("Found BLE device {Device}", controller.DisplayName);
        _bleService.BatteryLevelChanged += level =>
        {
            BatteryLevel = level;
            BatteryLevelChanged?.Invoke(level);
        };
        _bleService.InputReportReceived += bytes =>
        {
            _inputQueue.Enqueue(bytes);
            _inputSignal.Release();
        };

        _viGEm.RumbleRequested += bytes =>
        {
            var encoded = RumbleEncoder.EncodeOutputReport(bytes);
            _ = _bleService.SendRumbleAsync(encoded);
        };
    }

    public bool KeyboardFallbackEnabled
    {
        get => _keyboardFallback.Enabled;
        set => _keyboardFallback.Enabled = value;
    }

    public async Task StartAsync(CancellationToken cancellationToken = default)
    {
        _processCts?.Cancel();
        _processCts = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
        _processTask = ProcessInputLoopAsync(_processCts.Token);

        var vigemReady = await _viGEm.StartAsync().ConfigureAwait(false);
        if (!vigemReady)
        {
            _logger.LogWarning("ViGEm failed to start. Keyboard fallback remains available.");
        }

        await _bleService.StartScanningAsync(cancellationToken).ConfigureAwait(false);
    }

    public async Task StopAsync()
    {
        _processCts?.Cancel();
        _inputSignal.Release();

        if (_processTask is not null)
        {
            try
            {
                await _processTask.ConfigureAwait(false);
            }
            catch (OperationCanceledException)
            {
                // ignored
            }
        }

        _keyboardFallback.ReleaseAll();
        _viGEm.Stop();
        await _bleService.StopAsync().ConfigureAwait(false);
    }

    private async Task ProcessInputLoopAsync(CancellationToken cancellationToken)
    {
        while (!cancellationToken.IsCancellationRequested)
        {
            await _inputSignal.WaitAsync(cancellationToken).ConfigureAwait(false);
            while (_inputQueue.TryDequeue(out var packet))
            {
                var parsed = InputParser.Parse(packet);
                if (parsed is null)
                {
                    continue;
                }

                LastState = parsed.Value;
                StateUpdated?.Invoke(parsed.Value);

                _keyboardFallback.Update(parsed.Value);
                await _viGEm.UpdateAsync(parsed.Value, cancellationToken).ConfigureAwait(false);
            }
        }
    }

    private void OnBleStatusChanged(ConnectionStatus status)
    {
        Status = status;
        StatusChanged?.Invoke(status);
    }

    public async ValueTask DisposeAsync()
    {
        await StopAsync().ConfigureAwait(false);
        _bleService.StatusChanged -= OnBleStatusChanged;
        await _bleService.DisposeAsync().ConfigureAwait(false);
        _viGEm.Dispose();
        _inputSignal.Dispose();
        _processCts?.Dispose();
    }
}
