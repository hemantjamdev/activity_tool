## 0.1.0

- Records screens, taps and Dio API calls to daily `.log` and `.html` files in
  the app's `activity-logs/` folder.
- `dart run activity_log:run` starts the log server and launches the app on
  Windows, macOS and Linux.
- `dart run activity_log:init` adds run configurations for VS Code and Android
  Studio.
- Each project has its own port and token, so several can log at once.
