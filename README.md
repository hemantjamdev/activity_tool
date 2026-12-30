# activity_log

> **For developers only.** This is a development tool, not a feature for your
> app's users. Use it in your own Flutter project, on your own computer: the logs
> are saved inside that project's folder and are not uploaded to any online
> service. Do not turn it on in the version you give to users.

Records what happens while you use your Flutter app during development (screens, taps and API calls) and writes it as a daily page in **`activity-logs/`**, inside your project.

You run your app as usual. The files appear by themselves.

```text
your_app/
  activity-logs/
    activity-2026-11-03.log
    activity-2026-11-03.html
  pubspec.yaml
```

## Setup

You need Flutter 3.38.1 or newer. It records Android, iOS and desktop apps.

**1. Add the package** to `pubspec.yaml`:

```yaml
dependencies:
  activity_log: ^1.0.0
```

Then run `flutter pub get`.

**2. Start it** in `main.dart`:

```dart
import 'package:activity_log/activity_log.dart';
import 'package:flutter/material.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  ActivityLog.start();
  runApp(const MyApp());
}
```

**That's all.** Use `flutter run` or your editor's Run button as always, then
open today's `.html` file in `activity-logs/`. Taps are already recorded. Screens and API
calls need [one more line each](#record-more-optional).

Recording is off in release builds. If anything goes wrong with the log, your
app and your build carry on without it.

## Choose what is stored (optional)

By default each API call is one line, which keeps the log small. Turn on only
what you need:

```dart
ActivityLog.start(
  request: true,   // full address, with its query
  header: true,    // headers sent
  payload: true,   // body sent
  response: true,  // body received
  enableUI: false, // a plain text file instead of the web page
);
```

| Flag | Default |
|---|---|
| `request`, `header`, `payload`, `response` | `false` |
| `enableUI` | `true` |

With `enableUI: false` the day is one `activity-<date>.txt`:

```text
Home
  10:00:00  Screen  Opened Home
  10:00:02  Tap     Tapped Cars

Cars
  10:00:03  Screen  Opened Cars
  10:00:04  API     POST car/search succeeded in 752 ms
```

Fields named like a secret, such as tokens, passwords and API keys, are hidden. Failed calls show their
error code even with every flag off.

## Record more (optional)

### Screens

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

### API calls

Use the one that matches your app:

```dart
// Dio
dio.interceptors.add(ActivityLogInterceptor());

// http: use this client in place of http.Client()
final client = ActivityLogClient();

// http.get(...) without a client: wrap everything in main() once, with
// import 'package:http/http.dart' as http;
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
  isFailure: (body) => body is Map && body['success'] == false,
  messageOf: (body) {
    if (body is! Map) return null;
    final raw = body['actualMessage'] ?? body['message'];
    return raw is String ? raw : null;
  },
);
```

`ActivityLogInterceptor()` and `ActivityLogClient()` both use these rules.

### Taps

Taps are recorded automatically, whatever state management you use. Typed
text and single digits (PIN pads) are never recorded. To choose the name
yourself, or to note a tab change:

```dart
ActivityLog.tap('Search');       // replaces the automatic name
ActivityLog.section('Orders');   // same route, new section name
```

## A real iPhone

An iPhone cannot reach your computer by itself, so launch with this instead of
`flutter run`. It takes the same options:

```bash
dart run activity_log:run
```

Use the same Wi-Fi, add `NSLocalNetworkUsageDescription` to `Info.plist`, and
accept the prompt. An Android phone that `adb devices` does not list can use
this command too. Simulators, emulators, desktop apps and other Android phones
do not need it.

## How it works

Flutter runs the package's build hook whenever it builds your app. The hook
starts a small server on your computer, and the app sends each line to it. The
server creates `activity-logs/` when the first line arrives, and closes itself
when it is no longer used. Each project has its own server, and the folder
ignores itself in Git.

`dart run activity_log:serve --stop` stops it by hand.

## Troubleshooting

| Symptom | What to do |
|---|---|
| No `activity-logs/` folder | Stop the app and run it again. Hot restart does not build, so it cannot start the server |
| `Activity log is not connected yet` | The same. On a real iPhone, see above |
| A macOS app does not connect | Add the `com.apple.security.network.client` entitlement |
| Nothing is recorded in a pub workspace | Launch with `dart run activity_log:run` from the app's folder |

Flutter web is not supported yet: the app runs, but nothing is recorded.

## API summary

| Call | Purpose |
|---|---|
| `ActivityLog.start(...)` | Starts recording |
| `start(enabled:)` | On or off. Without it, on except in release builds |
| `start(request:, header:, payload:, response:)` | API details to store |
| `start(enableUI:)` | Web page, or text only |
| `start(recordTaps:)` | Automatic taps. On by default |
| `start(routeLabels:, screenName:)` | Your own names for screens |
| `start(isFailure:, messageOf:)` | How your API reports errors |
| `ActivityLog.navigatorObserver()` | Screen changes via `Navigator` |
| `ActivityLog.route(...)` | Screen changes (GetX / manual) |
| `ActivityLog.tap` / `section` | Buttons and in-route tabs |
| `ActivityLogInterceptor()` | Dio request / response rows |
| `ActivityLogClient()` | `http` request / response rows |
| `ActivityLog.recordExchange(...)` | API calls made any other way |
| `ActivityLog.httpBody(...)` | Saves your own text to `http-logs/` |
| `dart run activity_log:run` | Launch on a real iPhone |

## Privacy

Secrets in headers, query keys and JSON field names (`password`, `token`, `authorization`, `api_key`, …) are hidden before a line is stored, and long bodies are shortened. The log can still contain personal data from your API, so keep it to yourself. Do not turn it on for production builds.

## License

MIT. See [LICENSE](LICENSE).
