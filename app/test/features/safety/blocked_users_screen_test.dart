// ugcrb2 — Profile → Blocked users: lists the caller's blocks, unblocks
// with confirmation, and reacts to blocks made elsewhere in the app.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:palateful/core/state/mutation_bus.dart';
import 'package:palateful/features/safety/blocked_users_screen.dart';

import '../../helpers/mutation_bus_test_helper.dart';
import 'safety_harness.dart';

void main() {
  late SafetyFakeApi api;

  setUp(() {
    api = SafetyFakeApi();
    registerSafetyFakes(api);
  });

  tearDown(unregisterSafetyFakes);

  void serverHasBlocked(String id, {String? username, String? name}) {
    final user = userJson(id, username: username, name: name);
    api.knownUsers[id] = user;
    api.serverBlocks.add({'user': user, 'blocked_at': '2026-12-15T10:00:00Z'});
  }

  Future<void> pumpScreen(WidgetTester tester) async {
    useTallView(tester);
    await tester.pumpWidget(safetyApp(const BlockedUsersScreen()));
    await tester.pumpAndSettle();
  }

  testWidgets('lists everyone I have blocked', (tester) async {
    serverHasBlocked('alice', username: 'alice', name: 'Alice A');
    serverHasBlocked('bob', name: 'Bob B');
    await pumpScreen(tester);

    expect(find.text('@alice'), findsOneWidget);
    expect(find.text('Alice A'), findsOneWidget);
    expect(find.text('Bob B'), findsOneWidget);
    expect(find.text('Unblock'), findsNWidgets(2));
  });

  testWidgets('a long name and Unblock fit a 320pt-wide phone',
      (tester) async {
    serverHasBlocked('long',
        username: 'a_really_long_username_for_a_small_phone',
        name: 'Somebody With An Unusually Long Display Name');
    useNarrowView(tester);
    await tester.pumpWidget(safetyApp(const BlockedUsersScreen()));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'no RenderFlex overflow');
    expect(find.byKey(const Key('unblock_long')), findsOneWidget);
  });

  testWidgets('says so when the list is empty', (tester) async {
    await pumpScreen(tester);
    expect(find.text("You haven't blocked anyone."), findsOneWidget);
  });

  testWidgets('a load failure offers Retry', (tester) async {
    api.listBlocksError = httpError(500);
    await pumpScreen(tester);
    expect(find.text('Could not load blocked users. Please try again.'),
        findsOneWidget);

    api.listBlocksError = null;
    serverHasBlocked('alice', username: 'alice');
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('@alice'), findsOneWidget);
  });

  testWidgets('Unblock asks, then removes the row without a refresh',
      (tester) async {
    serverHasBlocked('alice', username: 'alice');
    serverHasBlocked('bob', username: 'bob');
    await pumpScreen(tester);

    await tester.tap(find.byKey(const Key('unblock_alice')));
    await tester.pumpAndSettle();
    expect(find.text('Unblock @alice?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('confirm_unblock_button')));
    await tester.pumpAndSettle();

    expect(api.unblockCalls, ['alice']);
    expect(find.byKey(const Key('blocked_user_alice')), findsNothing);
    expect(find.byKey(const Key('blocked_user_bob')), findsOneWidget);
    expect(find.text('Unblocked @alice'), findsOneWidget);
  });

  testWidgets('Cancel leaves the block in place', (tester) async {
    serverHasBlocked('alice', username: 'alice');
    await pumpScreen(tester);
    await tester.tap(find.byKey(const Key('unblock_alice')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(api.unblockCalls, isEmpty);
    expect(find.byKey(const Key('blocked_user_alice')), findsOneWidget);
  });

  testWidgets('an unblock failure keeps the row and offers Retry',
      (tester) async {
    serverHasBlocked('alice', username: 'alice');
    await pumpScreen(tester);
    api.unblockError = httpError(500);

    await tester.tap(find.byKey(const Key('unblock_alice')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm_unblock_button')));
    await tester.pumpAndSettle();

    expect(find.text("Couldn't unblock user"), findsOneWidget);
    expect(find.byKey(const Key('blocked_user_alice')), findsOneWidget);

    api.unblockError = null;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(api.unblockCalls, ['alice']);
    expect(find.byKey(const Key('blocked_user_alice')), findsNothing);
  });

  testWidgets('a block made on another screen appears without a refresh',
      (tester) async {
    await pumpScreen(tester);
    expect(find.text("You haven't blocked anyone."), findsOneWidget);
    final callsBefore = api.listBlocksCalls;

    // The server already has the block; the bus event is what tells this
    // screen to look again (UserSafetyService emits it after the POST).
    serverHasBlocked('carol', username: 'carol');
    await pumpWithMutation(tester, const UserBlocked(userId: 'carol'));
    await tester.pumpAndSettle();

    expect(api.listBlocksCalls, callsBefore + 1);
    expect(find.text('@carol'), findsOneWidget);
  });
}
