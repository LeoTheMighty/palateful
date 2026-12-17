// ugcrb2 — the shared Report and Block flows every surface uses: the
// report sheet (reason + optional details, confirms it was sent, failures
// through showMutationFailureSnackbar) and the block confirmation.

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:palateful/core/state/mutation_bus.dart';
import 'package:palateful/features/safety/services/user_safety_service.dart';
import 'package:palateful/features/safety/widgets/user_safety_actions.dart';

import 'safety_harness.dart';

/// A row with one other user's Report / Block menu, and my own row.
class _Host extends StatelessWidget {
  const _Host();

  @override
  Widget build(BuildContext context) => const Scaffold(
        body: Column(
          children: [
            ListTile(
              title: Text('Alice'),
              trailing: UserSafetyMenu(userId: 'alice', displayName: '@alice'),
            ),
            ListTile(
              title: Text('Me'),
              trailing: UserSafetyMenu(userId: 'me', displayName: '@me'),
            ),
          ],
        ),
      );
}

void main() {
  late SafetyFakeApi api;
  late List<MutationEvent> events;
  late StreamSubscription<MutationEvent> sub;

  setUp(() {
    api = SafetyFakeApi();
    registerSafetyFakes(api);
    events = [];
    sub = mutationBusStream().listen(events.add);
  });

  tearDown(() async {
    await sub.cancel();
    unregisterSafetyFakes();
  });

  Future<void> pumpHost(WidgetTester tester) async {
    useTallView(tester);
    await tester.pumpWidget(safetyApp(const _Host()));
    await tester.pumpAndSettle();
  }

  group('menu', () {
    testWidgets('offers Report and Block for another user, nothing for me',
        (tester) async {
      await pumpHost(tester);
      expect(find.byKey(const Key('user_safety_menu_alice')), findsOneWidget);
      expect(find.byKey(const Key('user_safety_menu_me')), findsNothing);

      await tester.tap(find.byKey(const Key('user_safety_menu_alice')));
      await tester.pumpAndSettle();
      expect(find.text('Report @alice'), findsOneWidget);
      expect(find.text('Block @alice'), findsOneWidget);
    });
  });

  group('report', () {
    testWidgets('needs a reason, then sends it with trimmed details',
        (tester) async {
      await pumpHost(tester);
      await chooseFromUserMenu(tester, 'alice', 'Report @alice');

      final send = find.byKey(const Key('report_send_button'));
      expect(tester.widget<FilledButton>(send).onPressed, isNull,
          reason: 'no reason chosen yet');

      await tester.tap(find.byKey(const Key('report_reason_harassment')));
      await tester.enterText(
          find.byKey(const Key('report_details_field')), '  keeps messaging  ');
      await tester.pump();
      expect(tester.widget<FilledButton>(send).onPressed, isNotNull);

      await tester.tap(send);
      await tester.pumpAndSettle();

      expect(api.reportCalls, [
        {
          'target_type': 'user',
          'target_id': 'alice',
          'reason': 'harassment',
          'details': 'keeps messaging',
        },
      ]);
      expect(find.byType(BottomSheet), findsNothing, reason: 'sheet closed');
      expect(find.text('Report sent to the Palateful team.'), findsOneWidget);
    });

    testWidgets('blank details are not sent', (tester) async {
      await pumpHost(tester);
      await chooseFromUserMenu(tester, 'alice', 'Report @alice');
      await tester.tap(find.byKey(const Key('report_reason_spam')));
      await tester.enterText(find.byKey(const Key('report_details_field')), '   ');
      await tester.tap(find.byKey(const Key('report_send_button')));
      await tester.pumpAndSettle();
      expect(api.reportCalls.single['details'], isNull);
    });

    testWidgets('every reason is offered with its server value',
        (tester) async {
      await pumpHost(tester);
      await chooseFromUserMenu(tester, 'alice', 'Report @alice');
      for (final reason in ReportReason.values) {
        expect(find.byKey(Key('report_reason_${reason.wire}')), findsOneWidget);
      }
      expect(
        ReportReason.values.map((r) => r.wire),
        ['spam', 'harassment', 'inappropriate', 'impersonation', 'other'],
      );
    });

    testWidgets('a failure says so and Retry sends the same report',
        (tester) async {
      await pumpHost(tester);
      api.reportError = httpError(500);
      await chooseFromUserMenu(tester, 'alice', 'Report @alice');
      await tester.tap(find.byKey(const Key('report_reason_spam')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('report_send_button')));
      await tester.pumpAndSettle();

      expect(find.text("Couldn't send report"), findsOneWidget);
      expect(find.text('Report sent to the Palateful team.'), findsNothing);
      expect(api.reportCalls, isEmpty);

      api.reportError = null;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(api.reportCalls.single['reason'], 'spam');
      expect(find.text('Report sent to the Palateful team.'), findsOneWidget);
    });

    testWidgets('the daily limit is named, not just "failed"', (tester) async {
      await pumpHost(tester);
      api.reportError = httpError(429);
      await chooseFromUserMenu(tester, 'alice', 'Report @alice');
      await tester.tap(find.byKey(const Key('report_reason_other')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('report_send_button')));
      await tester.pumpAndSettle();
      expect(find.text("Couldn't send report — daily limit reached"),
          findsOneWidget);
    });
  });

  group('block', () {
    testWidgets('asks first; Cancel sends nothing', (tester) async {
      await pumpHost(tester);
      await chooseFromUserMenu(tester, 'alice', 'Block @alice');

      expect(find.text('Block @alice?'), findsOneWidget);
      expect(find.text(blockConfirmationBody('@alice')), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(api.blockCalls, isEmpty);
      expect(events.whereType<UserBlocked>(), isEmpty);
    });

    testWidgets('confirming blocks, emits UserBlocked and says so',
        (tester) async {
      await pumpHost(tester);
      await chooseFromUserMenu(tester, 'alice', 'Block @alice');
      await confirmBlock(tester);

      expect(api.blockCalls, ['alice']);
      expect(events.whereType<UserBlocked>().single.userId, 'alice');
      expect(find.text('Blocked @alice'), findsOneWidget);
    });

    testWidgets('a failure emits nothing, says so, and Retry blocks',
        (tester) async {
      await pumpHost(tester);
      api.blockError = httpError(500);
      await chooseFromUserMenu(tester, 'alice', 'Block @alice');
      await confirmBlock(tester);

      expect(find.text("Couldn't block user"), findsOneWidget);
      expect(events.whereType<UserBlocked>(), isEmpty);

      api.blockError = null;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(api.blockCalls, ['alice']);
      expect(events.whereType<UserBlocked>().single.userId, 'alice');
    });

    testWidgets('a failure after the row is gone still says so',
        (tester) async {
      useTallView(tester);
      final showRow = ValueNotifier(true);
      await tester.pumpWidget(safetyApp(Scaffold(
        body: ValueListenableBuilder<bool>(
          valueListenable: showRow,
          builder: (_, show, _) => show
              ? const ListTile(
                  title: Text('Alice'),
                  trailing:
                      UserSafetyMenu(userId: 'alice', displayName: '@alice'),
                )
              : const SizedBox.shrink(),
        ),
      )));
      await tester.pumpAndSettle();

      final gate = Completer<void>();
      api
        ..blockGate = gate.future
        ..blockError = httpError(500);
      await chooseFromUserMenu(tester, 'alice', 'Block @alice');
      await tester.tap(find.byKey(const Key('confirm_block_button')));
      await tester.pump();

      showRow.value = false; // the row leaves while the request is in flight
      await tester.pump();
      gate.complete();
      await tester.pumpAndSettle();

      expect(find.text("Couldn't block user"), findsOneWidget);
    });

    test('the confirmation promises only what the server does', () {
      final body = blockConfirmationBody('@alice');
      // docs/BLOCK_AND_REPORT.md: shared spaces are left alone and the
      // blocked user is not notified. If either changes, so must this.
      expect(body, contains('stay shared'));
      expect(body, contains("isn't notified"));
      expect(body, isNot(contains('remove them from')));
    });
  });
}
