// ModalRouteTracker (shake-to-report FR-6, design § Modal-route tracking):
// a dialog or sheet topmost on ANY navigator counts; one covered by a page,
// popped, or on a navigator that is gone does not.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:palateful/core/shake/modal_route_tracker.dart';

void main() {
  testWidgets('a dialog on top counts; popped or covered by a page, not',
      (tester) async {
    final tracker = ModalRouteTracker();
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(
      navigatorKey: nav,
      navigatorObservers: [tracker.observer()],
      home: const Scaffold(body: Text('home')),
    ));
    expect(tracker.modalOnTop, isFalse);

    unawaited(showDialog<void>(
        context: nav.currentContext!, builder: (_) => const Text('dialog')));
    await tester.pumpAndSettle();
    expect(tracker.modalOnTop, isTrue);

    unawaited(nav.currentState!.push(MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('page')))));
    await tester.pumpAndSettle();
    expect(tracker.modalOnTop, isFalse, reason: 'a page covers the dialog');

    nav.currentState!.pop();
    await tester.pumpAndSettle();
    expect(tracker.modalOnTop, isTrue, reason: 'the dialog is on top again');

    nav.currentState!.pop();
    await tester.pump();
    expect(tracker.modalOnTop, isFalse, reason: 'popping counts at once');
    await tester.pumpAndSettle();
  });

  testWidgets('a sheet on a nested navigator counts; each navigator has its '
      'own observer', (tester) async {
    final tracker = ModalRouteTracker();
    final inner = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(
      navigatorObservers: [tracker.observer()],
      home: Scaffold(
        body: Navigator(
          key: inner,
          observers: [tracker.observer()],
          onGenerateRoute: (_) => MaterialPageRoute<void>(
              builder: (_) => const Scaffold(body: Text('tab'))),
        ),
      ),
    ));
    expect(tester.takeException(), isNull,
        reason: 'one observer per navigator: no double attach');
    expect(tracker.modalOnTop, isFalse);

    unawaited(showModalBottomSheet<void>(
        context: inner.currentContext!, builder: (_) => const Text('sheet')));
    await tester.pumpAndSettle();
    expect(tracker.modalOnTop, isTrue);

    inner.currentState!.pop();
    await tester.pumpAndSettle();
    expect(tracker.modalOnTop, isFalse);
  });

  testWidgets('a navigator that is gone no longer counts', (tester) async {
    final tracker = ModalRouteTracker();
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(
      navigatorKey: nav,
      navigatorObservers: [tracker.observer()],
      home: const Scaffold(body: Text('home')),
    ));
    unawaited(showDialog<void>(
        context: nav.currentContext!, builder: (_) => const Text('dialog')));
    await tester.pumpAndSettle();
    expect(tracker.modalOnTop, isTrue);

    await tester.pumpWidget(const SizedBox());
    expect(tracker.modalOnTop, isFalse);
  });
}
