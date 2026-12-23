## 0.2.0

- `ActivityLogClient` records calls made with the `http` package.
- Buttons are recorded automatically. Use `recordTaps: false` to turn it off.
- Screens opened without a route name are recorded by their widget's name.
- Secrets inside JSON sent or received as text are now hidden too.
- Works with Dart 3.8 and Dio 5.2 or newer.

## 0.1.0

- Records screens, taps and Dio API calls to daily `.log` and `.html` files in
  the app's `activity-logs/` folder.
- `dart run activity_log:run` starts the log server and launches the app on
  Windows, macOS and Linux.
- `dart run activity_log:init` adds run configurations for VS Code and Android
  Studio.
- Each project has its own port and token, so several can log at once.
