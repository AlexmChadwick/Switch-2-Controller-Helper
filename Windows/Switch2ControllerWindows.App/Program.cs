using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging;
using Switch2ControllerWindows.App;
using Switch2ControllerWindows.App.Services;
using Switch2ControllerWindows.Core.Models;

var services = new ServiceCollection()
    .AddLogging(logging =>
    {
        logging.ClearProviders();
        logging.AddSimpleConsole(options =>
        {
            options.SingleLine = true;
            options.TimestampFormat = "HH:mm:ss ";
        });
        logging.SetMinimumLevel(LogLevel.Information);
    })
    .AddSingleton<BleService>()
    .AddSingleton<ViGEmGamepadService>()
    .AddSingleton<KeyboardFallbackService>()
    .AddSingleton<AppController>()
    .BuildServiceProvider();

var logger = services.GetRequiredService<ILoggerFactory>().CreateLogger("Program");
var app = services.GetRequiredService<AppController>();

app.StatusChanged += status =>
{
    Console.WriteLine($"Status: {StatusText(status)}");
};

app.BatteryLevelChanged += level =>
{
    Console.WriteLine($"Battery: {(level is null ? "N/A" : $"{level}%")}");
};

app.StateUpdated += state =>
{
    if (state.AnyButtonPressed)
    {
        Console.WriteLine($"Buttons: {string.Join(", ", state.PressedButtons)}");
    }
};

Console.WriteLine("Switch 2 Controller Helper (Windows)");
Console.WriteLine("Commands: [k] toggle keyboard fallback, [d] dump sticks, [q] quit");
Console.WriteLine("Ensure ViGEmBus is installed and controller is in pairing mode.");

using var appCts = new CancellationTokenSource();
await app.StartAsync(appCts.Token);

var running = true;
while (running)
{
    if (!Console.KeyAvailable)
    {
        await Task.Delay(50);
        continue;
    }

    var key = Console.ReadKey(intercept: true).Key;
    switch (key)
    {
        case ConsoleKey.K:
            app.KeyboardFallbackEnabled = !app.KeyboardFallbackEnabled;
            Console.WriteLine($"Keyboard fallback: {(app.KeyboardFallbackEnabled ? "ON" : "OFF")}");
            break;
        case ConsoleKey.D:
            var s = app.LastState;
            Console.WriteLine($"LX={s.LeftStickX:F2} LY={s.LeftStickY:F2} RX={s.RightStickX:F2} RY={s.RightStickY:F2} LT={s.TriggerL:F2} RT={s.TriggerR:F2}");
            Console.WriteLine($"IMU accel=({s.AccelX},{s.AccelY},{s.AccelZ}) gyro=({s.GyroX},{s.GyroY},{s.GyroZ})");
            break;
        case ConsoleKey.Q:
            running = false;
            break;
    }
}

await app.StopAsync();

static string StatusText(ConnectionStatus status) => status switch
{
    ConnectionStatus.Disconnected => "Disconnected",
    ConnectionStatus.Searching => "Searching...",
    ConnectionStatus.Connecting => "Connecting...",
    ConnectionStatus.Connected => "Connected",
    ConnectionStatus.Error => "Error",
    _ => status.ToString()
};
