import 'package:flutter/widgets.dart';

import 'activity_log.dart';

/// Records push / pop / replace as screen changes.
class ActivityLogNavigatorObserver extends NavigatorObserver {
  void _record(Route<dynamic>? route, {required bool isBack}) {
    final name = route?.settings.name?.trim();
    if (name == null || name.isEmpty) return;
    ActivityLog.route(location: name, isBack: isBack);
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _record(route, isBack: false);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _record(previousRoute, isBack: true);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    _record(newRoute, isBack: false);
  }
}
