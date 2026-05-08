using System.Collections.Concurrent;
using System.Runtime.InteropServices.WindowsRuntime;
using Microsoft.Extensions.Logging;
using Switch2ControllerWindows.Core.BLE;
using Switch2ControllerWindows.Core.Models;
using Windows.Devices.Bluetooth;
using Windows.Devices.Bluetooth.Advertisement;
using Windows.Devices.Bluetooth.GenericAttributeProfile;
using Windows.Storage.Streams;

namespace Switch2ControllerWindows.App.Services;

public sealed class BleService : IAsyncDisposable
{
    private readonly ILogger<BleService> _logger;
    private readonly SemaphoreSlim _gattLock = new(1, 1);
    private readonly ConcurrentDictionary<Guid, GattCharacteristic> _notifyCharacteristics = new();
    private readonly ConcurrentDictionary<ulong, DiscoveredController> _seenControllers = new();

    private BluetoothLEAdvertisementWatcher? _watcher;
    private BluetoothLEDevice? _device;
    private GattDeviceService? _nintendoService;
    private GattCharacteristic? _outputCharacteristic;
    private GattCharacteristic? _initWriteCharacteristic;
    private GattCharacteristic? _batteryCharacteristic;
    private ulong? _lastConnectedAddress;
    private byte _packetCounter;

    private CancellationTokenSource? _lifetimeCts;
    private Task? _reconnectTask;

    public event Action<ConnectionStatus>? StatusChanged;
    public event Action<DiscoveredController>? DeviceDiscovered;
    public event Action<byte[]>? InputReportReceived;
    public event Action<int>? BatteryLevelChanged;

    public BleService(ILogger<BleService> logger)
    {
        _logger = logger;
    }

    public Task StartScanningAsync(CancellationToken cancellationToken = default)
    {
        _lifetimeCts?.Cancel();
        _lifetimeCts = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);

        _watcher ??= new BluetoothLEAdvertisementWatcher
        {
            ScanningMode = BluetoothLEScanningMode.Active
        };

        _watcher.Received -= OnAdvertisementReceived;
        _watcher.Stopped -= OnWatcherStopped;
        _watcher.Received += OnAdvertisementReceived;
        _watcher.Stopped += OnWatcherStopped;

        _watcher.Start();
        _logger.LogInformation("Scanning for Switch 2 BLE controllers...");
        StatusChanged?.Invoke(ConnectionStatus.Searching);
        return Task.CompletedTask;
    }

    public async Task ConnectAsync(ulong bluetoothAddress, CancellationToken cancellationToken = default)
    {
        _lastConnectedAddress = bluetoothAddress;
        StatusChanged?.Invoke(ConnectionStatus.Connecting);

        await _gattLock.WaitAsync(cancellationToken).ConfigureAwait(false);
        try
        {
            await ResetConnectionStateAsync().ConfigureAwait(false);

            _device = await BluetoothLEDevice.FromBluetoothAddressAsync(bluetoothAddress);
            if (_device is null)
            {
                throw new InvalidOperationException("Failed to open BLE device.");
            }

            _device.ConnectionStatusChanged += OnConnectionStatusChanged;
            _logger.LogInformation("Connected at transport level to {Name} ({Address:X})", _device.Name, bluetoothAddress);

            await DiscoverGattAsync(cancellationToken).ConfigureAwait(false);
            await SubscribeToNotificationsAsync(cancellationToken).ConfigureAwait(false);
            await SendInitCommandsAsync(cancellationToken).ConfigureAwait(false);

            StatusChanged?.Invoke(ConnectionStatus.Connected);
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "ConnectAsync failed");
            StatusChanged?.Invoke(ConnectionStatus.Error);
            throw;
        }
        finally
        {
            _gattLock.Release();
        }
    }

    public async Task StopAsync()
    {
        _lifetimeCts?.Cancel();
        _watcher?.Stop();

        if (_reconnectTask is not null)
        {
            try
            {
                await _reconnectTask.ConfigureAwait(false);
            }
            catch (OperationCanceledException)
            {
                // ignored
            }
        }

        await ResetConnectionStateAsync().ConfigureAwait(false);
        StatusChanged?.Invoke(ConnectionStatus.Disconnected);
    }

    public async Task SendRumbleAsync(ReadOnlyMemory<byte> rumbleBytes, CancellationToken cancellationToken = default)
    {
        if (_outputCharacteristic is null)
        {
            return;
        }

        var payload = new byte[10];
        payload[0] = BleConstants.OutputRumbleOnly;
        payload[1] = _packetCounter;
        _packetCounter = (byte)((_packetCounter + 1) & 0x0F);

        var copyLen = Math.Min(8, rumbleBytes.Length);
        rumbleBytes.Span[..copyLen].CopyTo(payload.AsSpan(2));

        await _gattLock.WaitAsync(cancellationToken).ConfigureAwait(false);
        try
        {
            var status = await _outputCharacteristic
                .WriteValueAsync(payload.AsBuffer(), GattWriteOption.WriteWithoutResponse);

            if (status != GattCommunicationStatus.Success)
            {
                _logger.LogWarning("Rumble write failed with status {Status}", status);
            }
        }
        finally
        {
            _gattLock.Release();
        }
    }

    public async Task SetLedAsync(byte[] ledPayload, CancellationToken cancellationToken = default)
    {
        if (_outputCharacteristic is null || ledPayload.Length == 0)
        {
            return;
        }

        await _gattLock.WaitAsync(cancellationToken).ConfigureAwait(false);
        try
        {
            var status = await _outputCharacteristic
                .WriteValueAsync(ledPayload.AsBuffer(), GattWriteOption.WriteWithoutResponse);
            if (status != GattCommunicationStatus.Success)
            {
                _logger.LogWarning("LED write failed with status {Status}", status);
            }
        }
        finally
        {
            _gattLock.Release();
        }
    }

    private async Task DiscoverGattAsync(CancellationToken cancellationToken)
    {
        if (_device is null)
        {
            throw new InvalidOperationException("Device is not connected.");
        }

        var serviceResult = await _device.GetGattServicesForUuidAsync(
            BleConstants.NintendoServiceUuid,
            BluetoothCacheMode.Uncached);

        if (serviceResult.Status != GattCommunicationStatus.Success || serviceResult.Services.Count == 0)
        {
            throw new InvalidOperationException($"Nintendo GATT service not found ({serviceResult.Status}).");
        }

        _nintendoService = serviceResult.Services[0];

        var characteristicResult = await _nintendoService.GetCharacteristicsAsync(BluetoothCacheMode.Uncached);
        if (characteristicResult.Status != GattCommunicationStatus.Success)
        {
            throw new InvalidOperationException($"Characteristic discovery failed ({characteristicResult.Status}).");
        }

        foreach (var characteristic in characteristicResult.Characteristics)
        {
            var props = characteristic.CharacteristicProperties;
            if (props.HasFlag(GattCharacteristicProperties.Notify) || props.HasFlag(GattCharacteristicProperties.Indicate))
            {
                _notifyCharacteristics[characteristic.Uuid] = characteristic;
            }

            if ((props.HasFlag(GattCharacteristicProperties.Write) || props.HasFlag(GattCharacteristicProperties.WriteWithoutResponse)) &&
                _outputCharacteristic is null)
            {
                _outputCharacteristic = characteristic;
            }

            if (characteristic.Uuid == BleConstants.InitWriteCharacteristicUuid)
            {
                _initWriteCharacteristic = characteristic;
            }
        }

        if (_notifyCharacteristics.Count == 0)
        {
            throw new InvalidOperationException("No notify characteristics discovered in Nintendo service.");
        }

        _logger.LogInformation("Nintendo service discovered with {Count} notify characteristics", _notifyCharacteristics.Count);

        await TrySetupBatteryCharacteristicAsync(cancellationToken).ConfigureAwait(false);
    }

    private async Task TrySetupBatteryCharacteristicAsync(CancellationToken cancellationToken)
    {
        if (_device is null)
        {
            return;
        }

        var batteryServiceResult = await _device.GetGattServicesForUuidAsync(GattServiceUuids.Battery, BluetoothCacheMode.Uncached);
        if (batteryServiceResult.Status != GattCommunicationStatus.Success || batteryServiceResult.Services.Count == 0)
        {
            return;
        }

        var service = batteryServiceResult.Services[0];
        var batteryCharResult = await service.GetCharacteristicsForUuidAsync(GattCharacteristicUuids.BatteryLevel, BluetoothCacheMode.Uncached);
        if (batteryCharResult.Status != GattCommunicationStatus.Success || batteryCharResult.Characteristics.Count == 0)
        {
            return;
        }

        _batteryCharacteristic = batteryCharResult.Characteristics[0];
        _batteryCharacteristic.ValueChanged += OnBatteryValueChanged;

        var notifyStatus = await _batteryCharacteristic.WriteClientCharacteristicConfigurationDescriptorAsync(
            GattClientCharacteristicConfigurationDescriptorValue.Notify);

        if (notifyStatus == GattCommunicationStatus.Success)
        {
            var initial = await _batteryCharacteristic.ReadValueAsync(BluetoothCacheMode.Uncached);
            if (initial.Status == GattCommunicationStatus.Success)
            {
                ParseAndRaiseBattery(initial.Value);
            }
        }
    }

    private async Task SubscribeToNotificationsAsync(CancellationToken cancellationToken)
    {
        foreach (var characteristic in _notifyCharacteristics.Values)
        {
            cancellationToken.ThrowIfCancellationRequested();

            characteristic.ValueChanged -= OnCharacteristicValueChanged;
            characteristic.ValueChanged += OnCharacteristicValueChanged;

            var status = await characteristic.WriteClientCharacteristicConfigurationDescriptorAsync(
                GattClientCharacteristicConfigurationDescriptorValue.Notify);

            if (status != GattCommunicationStatus.Success)
            {
                _logger.LogWarning("Failed to subscribe to {Uuid}: {Status}", characteristic.Uuid, status);
            }
        }
    }

    private async Task SendInitCommandsAsync(CancellationToken cancellationToken)
    {
        if (_initWriteCharacteristic is null)
        {
            return;
        }

        var first = await _initWriteCharacteristic.WriteValueAsync(BleConstants.InitCommand1.AsBuffer(), GattWriteOption.WriteWithoutResponse);
        if (first != GattCommunicationStatus.Success)
        {
            _logger.LogWarning("Init command 1 write status {Status}", first);
            return;
        }

        await Task.Delay(TimeSpan.FromMilliseconds(100), cancellationToken).ConfigureAwait(false);
        var second = await _initWriteCharacteristic.WriteValueAsync(BleConstants.InitCommand2.AsBuffer(), GattWriteOption.WriteWithoutResponse);
        if (second != GattCommunicationStatus.Success)
        {
            _logger.LogWarning("Init command 2 write status {Status}", second);
        }
    }

    private void OnAdvertisementReceived(BluetoothLEAdvertisementWatcher sender, BluetoothLEAdvertisementReceivedEventArgs args)
    {
        var name = args.Advertisement.LocalName ?? string.Empty;

        var manufacturerData = args.Advertisement.ManufacturerData.FirstOrDefault();
        var manufacturerBytes = manufacturerData is null ? Array.Empty<byte>() : ReadBuffer(manufacturerData.Data);
        var isNintendo = BleConstants.IsNintendoManufacturerData(manufacturerBytes);

        var services = args.Advertisement.ServiceUuids?.ToList() ?? new List<Guid>();
        var discovered = new DiscoveredController(
            args.BluetoothAddress,
            name,
            args.RawSignalStrengthInDBm,
            isNintendo,
            BitConverter.ToString(manufacturerBytes),
            services);

        _seenControllers.AddOrUpdate(args.BluetoothAddress, discovered, (_, _) => discovered);
        DeviceDiscovered?.Invoke(discovered);

        if (_lastConnectedAddress is not null || string.IsNullOrWhiteSpace(name) && !isNintendo)
        {
            return;
        }

        if (BleConstants.ControllerNamePatterns.Any(pattern => name.Contains(pattern, StringComparison.OrdinalIgnoreCase)) || isNintendo)
        {
            _lastConnectedAddress = args.BluetoothAddress;
            _ = ConnectAsync(args.BluetoothAddress, _lifetimeCts?.Token ?? CancellationToken.None);
            _watcher?.Stop();
        }
    }

    private void OnWatcherStopped(BluetoothLEAdvertisementWatcher sender, BluetoothLEAdvertisementWatcherStoppedEventArgs args)
    {
        _logger.LogInformation("BLE watcher stopped: {Error}", args.Error);
    }

    private void OnConnectionStatusChanged(BluetoothLEDevice sender, object args)
    {
        if (sender.ConnectionStatus == BluetoothConnectionStatus.Connected)
        {
            return;
        }

        _logger.LogWarning("BLE disconnected. Scheduling reconnect.");
        StatusChanged?.Invoke(ConnectionStatus.Disconnected);

        _reconnectTask = Task.Run(async () =>
        {
            var token = _lifetimeCts?.Token ?? CancellationToken.None;
            while (!token.IsCancellationRequested && _lastConnectedAddress is ulong address)
            {
                try
                {
                    await Task.Delay(TimeSpan.FromSeconds(2), token).ConfigureAwait(false);
                    await ConnectAsync(address, token).ConfigureAwait(false);
                    return;
                }
                catch (OperationCanceledException)
                {
                    return;
                }
                catch (Exception ex)
                {
                    _logger.LogWarning(ex, "Reconnect attempt failed, retrying");
                }
            }
        });
    }

    private void OnCharacteristicValueChanged(GattCharacteristic sender, GattValueChangedEventArgs args)
    {
        var bytes = ReadBuffer(args.CharacteristicValue);
        if (bytes.Length == 0)
        {
            return;
        }

        // Switch 2 input reports are observed as 63 bytes and 112 bytes.
        if (bytes.Length == 63 || bytes.Length == 112 || sender.Uuid == BleConstants.InputCharacteristicUuid)
        {
            InputReportReceived?.Invoke(bytes);
        }
    }

    private void OnBatteryValueChanged(GattCharacteristic sender, GattValueChangedEventArgs args)
    {
        ParseAndRaiseBattery(args.CharacteristicValue);
    }

    private void ParseAndRaiseBattery(IBuffer? buffer)
    {
        if (buffer is null)
        {
            return;
        }

        var bytes = ReadBuffer(buffer);
        if (bytes.Length < 1)
        {
            return;
        }

        BatteryLevelChanged?.Invoke(bytes[0]);
    }

    private static byte[] ReadBuffer(IBuffer buffer)
    {
        var dataReader = DataReader.FromBuffer(buffer);
        var bytes = new byte[buffer.Length];
        dataReader.ReadBytes(bytes);
        return bytes;
    }

    private async Task ResetConnectionStateAsync()
    {
        if (_batteryCharacteristic is not null)
        {
            _batteryCharacteristic.ValueChanged -= OnBatteryValueChanged;
            _batteryCharacteristic = null;
        }

        foreach (var characteristic in _notifyCharacteristics.Values)
        {
            characteristic.ValueChanged -= OnCharacteristicValueChanged;
            try
            {
                await characteristic.WriteClientCharacteristicConfigurationDescriptorAsync(
                    GattClientCharacteristicConfigurationDescriptorValue.None);
            }
            catch
            {
                // ignored during cleanup
            }
        }

        _notifyCharacteristics.Clear();
        _outputCharacteristic = null;
        _initWriteCharacteristic = null;

        _nintendoService?.Dispose();
        _nintendoService = null;

        if (_device is not null)
        {
            _device.ConnectionStatusChanged -= OnConnectionStatusChanged;
            _device.Dispose();
            _device = null;
        }
    }

    public async ValueTask DisposeAsync()
    {
        await StopAsync().ConfigureAwait(false);
        _gattLock.Dispose();
        _lifetimeCts?.Dispose();
    }
}
