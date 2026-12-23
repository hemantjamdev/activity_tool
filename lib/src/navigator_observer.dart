import 'package:flutter/widgets.dart';

import 'activity_log.dart';

/// Records push / pop / replace as screen changes.
///
/// A page without a route name is recorded by its widget, so
/// `MaterialPageRoute(builder: (_) => const ProductPage())` is `Product Page`.
class ActivityLogNavigatorObserver extends NavigatorObserver {
  static final _names = Expando<String>();

  void _record(Route<dynamic>? route, {required bool isBack}) {
    if (route == null || !ActivityLog.isEnabled) return;
    final name = route.settings.name?.trim() ?? '';
    if (name.isNotEmpty) {
      ActivityLog.route(location: name, isBack: isBack);
      return;
    }
    if (route is! PageRoute) return;
    final known = _names[route];
    if (known != null) {
      ActivityLog.route(location: known, isBack: isBack);
      return;
    }
    // The page is built in the coming frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!route.isCurrent) return;
      final found = _names[route] = _pageName(route) ?? 'Unnamed screen';
      ActivityLog.route(location: found, isBack: isBack);
    });
  }

  /// The widget the route's builder returned. Page routes wrap it in a
  /// [Semantics] that marks the start of a route.
  static String? _pageName(PageRoute<dynamic> route) {
    String? name;
    void visit(Element element) {
      if (name != null) return;
      final widget = element.widget;
      if (widget is Semantics && widget.properties.scopesRoute == true) {
        final page = widget.child;
        if (page != null) name = _words(page.runtimeType.toString());
        return;
      }
      element.visitChildElements(visit);
    }

    route.subtreeContext?.visitChildElements(visit);
    return name;
  }

  static String _words(String type) => type
      .split('<')
      .first
      .replaceAll('_', '')
      .replaceAllMapped(RegExp('(?<=[a-z0-9])[A-Z]'), (m) => ' ${m[0]}');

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
