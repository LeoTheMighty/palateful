import 'package:flutter/widgets.dart';

/// Knows whether a modal route (a dialog, a bottom sheet, a popup menu) is
/// topmost on any of the app's navigators (PRD FR-6, design § Modal-route
/// tracking).
///
/// The app has a root navigator and one per bottom-nav tab, and dialogs and
/// sheets land on whichever is nearest their call site (design RQ6), so no
/// single navigator can answer. Each navigator gets its own observer from
/// [observer]; the tracker asks them all. That covers every existing
/// `showDialog` and `showModalBottomSheet` call site without editing any.
///
/// One observer per navigator, never shared: a `NavigatorObserver` may
/// attach to exactly one navigator (`HeroControllerScope` asserts it in
/// debug, and release silently keeps only the last attach — see
/// `_perfObserver` in `app_router.dart`).
class ModalRouteTracker {
  final List<_ModalRouteObserver> _observers = [];

  /// A new observer for one navigator's `observers:` list.
  NavigatorObserver observer() {
    final o = _ModalRouteObserver();
    _observers.add(o);
    return o;
  }

  /// True while a [PopupRoute] is the topmost route of any navigator that
  /// is still mounted.
  bool get modalOnTop => _observers.any((o) => o.modalOnTop);
}

class _ModalRouteObserver extends NavigatorObserver {
  Route<dynamic>? _top;

  bool get modalOnTop => navigator != null && _top is PopupRoute;

  @override
  void didChangeTop(Route<dynamic> topRoute, Route<dynamic>? previousTopRoute) {
    _top = topRoute;
  }
}
