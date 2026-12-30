## 1.0.0

- First release on pub.dev.
- API keys, passcodes, credentials and session ids are now hidden too, as are
  secrets in form bodies and other plain text.
- Screen names no longer include a route's query.
- The commands are only available as `dart run activity_log:<command>`, and are
  no longer installed under the global names `init`, `run` and `serve`.

## 0.2.0

- Plain `flutter run` and every editor's Run button now record. Flutter starts
  the log server while it builds, so there is nothing to launch or configure.
- `request`, `header`, `payload` and `response` choose which API details are
  stored. All are off, so a call is one line unless you ask for more.
- `enableUI: false` writes one text file grouped by screen, and no page.
- A line sent twice after a slow answer is written once.
- Secrets are hidden in `http-logs/` too.
- Long responses are shortened, and the page of a long day is rebuilt less
  often.
- A mistake in a function given to `start` can no longer reach the app.
- `ActivityLogClient` records calls made with the `http` package.
- Buttons are recorded automatically. Use `recordTaps: false` to turn it off.
- Screens opened without a route name are recorded by their widget's name.
- Secrets inside JSON sent or received as text are now hidden too.
- Works with Flutter 3.38.1 and Dio 5.2 or newer.

## 0.1.0

- Records screens, taps and Dio API calls to daily `.log` and `.html` files in
  the app's `activity-logs/` folder.
- `dart run activity_log:run` starts the log server and launches the app on
  Windows, macOS and Linux.
- `dart run activity_log:init` adds run configurations for VS Code and Android
  Studio.
- Each project has its own port and token, so several can log at once.
