import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// Watches touches for the whole app and names the button under each tap.
///
/// It only listens. It never takes part in deciding which gesture wins, so
/// it cannot change how the app responds.
class TapRecorder {
  TapRecorder(this._write);

  final void Function(String label) _write;

  PointerDownEvent? _down;

  /// What was under the finger, deepest first. Taken at touch-down because
  /// opening a screen makes Flutter block the old one immediately.
  List<HitTestTarget> _touched = const [];
  String? _pending;
  bool _running = false;

  void start() {
    try {
      GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
      _running = true;
    } catch (_) {
      debugPrint(
        'Activity log: taps are not recorded automatically. Call '
        'WidgetsFlutterBinding.ensureInitialized() before ActivityLog.start().',
      );
    }
  }

  void stop() {
    if (!_running) return;
    _running = false;
    _down = null;
    _pending = null;
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
  }

  /// The app named this tap itself, which replaces the automatic one.
  void discard() {
    _down = null;
    _pending = null;
  }

  /// Writes a tap that is still being handled. Called before a screen change,
  /// because a button's callback runs before this class sees the finger lift.
  void flush() {
    final down = _down;
    _down = null;
    final label = _pending ?? (down == null ? null : _touchedLabel());
    _pending = null;
    if (label != null) _write(label);
  }

  void _onPointer(PointerEvent event) {
    if (event is PointerDownEvent) {
      flush();
      if (event.buttons != kPrimaryButton) return;
      _down = event;
      final hit = HitTestResult();
      GestureBinding.instance.hitTestInView(hit, event.position, event.viewId);
      _touched = [for (final entry in hit.path) entry.target];
      return;
    }
    final down = _down;
    if (down == null || event.pointer != down.pointer) return;
    if (event is PointerCancelEvent) {
      _down = null;
    } else if (event is PointerMoveEvent) {
      // A scroll or a drag.
      if ((event.position - down.position).distance > kTouchSlop) _down = null;
    } else if (event is PointerUpEvent) {
      _down = null;
      _pending = _touchedLabel();
      // The app's own callback may still run in this event and name the tap.
      if (_pending != null) scheduleMicrotask(flush);
    }
  }

  String? _touchedLabel() {
    try {
      final depth = <Object, int>{};
      for (final target in _touched) {
        depth.putIfAbsent(target, () => depth.length);
      }
      Element? best;
      var bestDepth = depth.length;
      void visit(Element element) {
        if (_acceptsTaps(element.widget)) {
          final found = depth[element.renderObject];
          if (found != null && found < bestDepth) {
            best = element;
            bestDepth = found;
          }
        }
        element.visitChildElements(visit);
      }

      WidgetsBinding.instance.rootElement?.visitChildElements(visit);
      final target = best;
      if (target == null || _coversScreen(target)) return null;
      return _nameOf(target);
    } catch (error) {
      debugPrint('TapRecorder._touchedLabel failed: $error');
      return null;
    } finally {
      _touched = const [];
    }
  }

  /// Buttons, ink wells, list tiles, switches and `GestureDetector.onTap` all
  /// build one of these. A disabled button has no tap recognizer.
  static bool _acceptsTaps(Widget widget) =>
      widget is RawGestureDetector &&
      (widget.gestures.containsKey(TapGestureRecognizer) ||
          _isTextField(widget));

  static bool _isTextField(RawGestureDetector widget) =>
      widget.gestures.containsKey(TapAndPanGestureRecognizer) ||
      widget.gestures.containsKey(TapAndHorizontalDragGestureRecognizer);

  /// A detector around a whole page, usually there to hide the keyboard.
  static bool _coversScreen(Element element) {
    final size = element.size;
    final view = View.maybeOf(element);
    if (size == null || view == null) return false;
    final screen = view.physicalSize / view.devicePixelRatio;
    return size.width > screen.width * 0.9 && size.height > screen.height * 0.7;
  }

  static String? _nameOf(Element target) {
    final texts = <String>[];
    String? described;
    void visit(Element element) {
      if (texts.length >= 2) return;
      final widget = element.widget;
      // Never read what the user typed.
      if (widget is EditableText) return;
      if (widget is Icon) {
        described ??= _clean(widget.semanticLabel);
        return;
      }
      if (widget is Offstage && widget.offstage) return;
      if (widget is Semantics) {
        described ??= _clean(widget.properties.label);
      } else if (_isTooltip(widget)) {
        described ??= _tooltipOf(widget);
      } else if (widget is Image) {
        described ??= _clean(widget.semanticLabel);
      } else if (widget is RichText) {
        final text = _clean(
          widget.text.toPlainText(
            includeSemanticsLabels: false,
            includePlaceholders: false,
          ),
        );
        if (text != null && !texts.contains(text)) texts.add(text);
        return;
      }
      element.visitChildElements(visit);
    }

    target.visitChildElements(visit);
    if (_isTextField(target.widget as RawGestureDetector)) {
      // Selectable text looks the same but has no label or hint.
      return texts.isEmpty ? null : '${texts.first} field';
    }
    if (texts.isNotEmpty) {
      final name = texts.join(' · ');
      // Keys of a PIN pad would spell out the PIN.
      if (RegExp(r'^\d$').hasMatch(name)) return 'a number key';
      return name.length <= 80 ? name : '${name.substring(0, 80)}…';
    }
    return described ?? _nameAround(target) ?? 'a button without a label';
  }

  /// A tooltip, semantics label or key that wraps just this button.
  static String? _nameAround(Element target) {
    final size = target.size ?? Size.zero;
    String? name;
    target.visitAncestorElements((element) {
      final widget = element.widget;
      final render = element.renderObject;
      if (render is RenderBox &&
          (render.size.width > size.width + 48 ||
              render.size.height > size.height + 48)) {
        return false;
      }
      if (_isTooltip(widget)) name = _tooltipOf(widget);
      if (widget is Semantics) name = _clean(widget.properties.label);
      final key = widget.key;
      if (name == null && key is ValueKey<String>) name = _clean(key.value);
      return name == null;
    });
    return name;
  }

  /// By name, because newer Flutter versions keep `Tooltip` in a separate
  /// package that an app may or may not use.
  static bool _isTooltip(Widget widget) =>
      widget.runtimeType.toString() == 'Tooltip';

  static String? _tooltipOf(Widget widget) {
    try {
      return _clean((widget as dynamic).message as String?);
    } catch (_) {
      return null;
    }
  }

  static String? _clean(String? raw) {
    if (raw == null) return null;
    final text = raw
        // Icon fonts draw with characters that have no meaning as text.
        .replaceAll(RegExp('[\uE000-\uF8FF\uFFFC]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return text.isEmpty ? null : text;
  }
}
