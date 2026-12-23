# activity_log

Records what a developer does in your Flutter app (screens, taps, API calls) and writes a daily journey into **`activity-logs/` at the host app's project root**.

The phone or simulator never writes that folder. The app sends each line to a small server on your machine; that server creates the `.log` and `.html` files.

```text
your_app/                  ← host project root
  activity-logs/
    activity-2026-11-03.log
    activity-2026-11-03.html
  pubspec.yaml             ← depends on activity_log
```

## Setup (3 steps)

### 1. Depend on the package

```yaml
dependencies:
  activity_log:
    git:
      url: https://github.com/hemantjamdev/activity_tool.git
      ref: v0.2.0
```

### 2. Wire the app (once)

```dart
import 'package:activity_log/activity_log.dart';
import 'package:flutter/foundation.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  ActivityLog.start(
    enabled: !kReleaseMode, // or your staging flag
    // optional: routeLabels: {'/home': 'Home', '/settings': 'Settings'},
  );
  runApp(const MyApp());
}
```

**Navigation — pick one:**

```dart
// MaterialApp / GoRouter
MaterialApp(
  navigatorObservers: [ActivityLog.navigatorObserver()],
  // ...
);

// GetX
GetMaterialApp(
  routingCallback: (routing) {
    if (routing == null) return;
    ActivityLog.route(
      location: routing.current,
      isBack: routing.isBack == true,
      isDialog: routing.isDialog == true,
      isBottomSheet: routing.isBottomSheet == true,
    );
  },
  // ...
);
```

Screens without a route name are recorded by their widget, so `ProductPage`
appears as "Product Page".

**API calls — use the one that matches your app:**

```dart
// Dio
dio.interceptors.add(ActivityLogInterceptor());

// http: use this client in place of http.Client()
final client = ActivityLogClient();

// http.get(...) without a client: wrap everything in main() once
void main() => http.runWithClient(() {
  WidgetsFlutterBinding.ensureInitialized();
  ActivityLog.start();
  runApp(const MyApp());
}, ActivityLogClient.new);
```

`ActivityLogClient` also works with packages that accept an `http.Client`.
For anything else, call `ActivityLog.recordExchange(...)`.

If your API marks errors inside a 200 body, configure that once in `start`:

```dart
ActivityLog.start(
  enabled: !kReleaseMode,
  isFailure: (body) => body is Map && body['success'] == false,
  messageOf: (body) {
    if (body is! Map) return null;
    final raw = body['actualMessage'] ?? body['message'];
    return raw is String ? raw : null;
  },
);
```

`ActivityLogInterceptor()` and `ActivityLogClient()` both use these rules.

**Taps** are recorded automatically, whatever state management you use. Typed
text and single digits (PIN pads) are never recorded. To choose the name
yourself, or to note a tab change:

```dart
ActivityLog.tap('Search');       // replaces the automatic name
ActivityLog.section('Orders');   // same route, new section name
```

### 3. Launch the app with the log

From your app's root, on Windows, macOS or Linux:

```bash
dart run activity_log:run              # same options as `flutter run`
dart run activity_log:run -d emulator-5554 --flavor staging
```

This starts the log server, creates today's files in `activity-logs/`, and
launches the app with the server's address built in.

**Using the IDE Run button instead**, run this once:

```bash
dart run activity_log:init             # or --ide=vscode / --ide=android-studio
```

It adds an "app with activity log" run configuration. Files you already have
are never changed; the text to merge is printed instead.

**Running the server separately:**

```bash
dart run activity_log:serve                # in this terminal
dart run activity_log:serve --background   # returns once it is ready
dart run activity_log:serve --stop
flutter run --dart-define-from-file=activity-logs/.config.json
```

Each project has its own port and token in `activity-logs/.config.json`, so
several projects can log at the same time. The folder ignores itself in Git.

## Troubleshooting

| Symptom | Cause |
|---|---|
| No `activity-logs/` folder | The server has not been started: use step 3. Installing a package cannot create files |
| `Activity log is off for this run` | The app was started with plain `flutter run`: use step 3 |
| `Start the log server with…` | The app has the address but the server is not running |
| A physical iPhone does not connect | Use the same Wi-Fi, add `NSLocalNetworkUsageDescription` to `Info.plist`, and accept the prompt |
| A physical Android phone does not connect | Check that `adb devices` lists it, or use the same Wi-Fi |
| A macOS app does not connect | Add the `com.apple.security.network.client` entitlement |
| Connected before, not after changing Wi-Fi | Relaunch, so the app gets the computer's new address |

Flutter web is not supported yet: the app runs, but nothing is recorded.

## API summary

| Call | Purpose |
|---|---|
| `ActivityLog.start(...)` | Enable recording, labels, API body rules |
| `ActivityLog.navigatorObserver()` | Screen changes via `Navigator` |
| `ActivityLog.route(...)` | Screen changes (GetX / manual) |
| `ActivityLog.tap` / `section` | Buttons and in-route tabs |
| `ActivityLogInterceptor()` | Dio request / response rows |
| `ActivityLogClient()` | `http` request / response rows |
| `dart run activity_log:run` | Start the log and launch the app |

## Privacy

Secrets in headers, query keys and JSON field names (`password`, `token`, `authorization`, …) are redacted before a line is stored. Bodies are clipped. Do not enable this in production builds that handle real customer data unless you accept that risk. 

## License

MIT. See [LICENSE](LICENSE).
