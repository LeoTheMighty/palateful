// ugcrb2 — Report / Block from a pending invitation, and from an invite
// link's preview. A block revokes pending invitations in both directions
// (ugcrb1), so the person's invitations leave both tabs at once.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:palateful/core/state/mutation_bus.dart';
import 'package:palateful/features/invitations/invitations_screen.dart';
import 'package:palateful/features/invitations/invite_link_preview_screen.dart';

import '../../helpers/mutation_bus_test_helper.dart';
import '../safety/safety_harness.dart';

Map<String, dynamic> _received(String id, String fromId, String book) => {
      'id': id,
      'resource_type': 'recipe_book',
      'resource_id': 'book-$id',
      'resource_name': book,
      'role_offered': 'viewer',
      'message': null,
      'created_at': '2026-12-15T10:00:00Z',  // age-independent — the invitations screen never renders created_at
      'expires_at': null,
      'from_user': userJson(fromId, username: fromId),
    };

Map<String, dynamic> _sent(String id, String toId, String book) => {
      'id': id,
      'resource_type': 'recipe_book',
      'resource_id': 'book-$id',
      'resource_name': book,
      'role_offered': 'editor',
      'to_email': null,
      'to_user': userJson(toId, username: toId),
    };

void main() {
  late SafetyFakeApi api;

  setUp(() {
    api = SafetyFakeApi()
      ..receivedInvitations = [
        _received('inv-a', 'alice', 'Alice Book'),
        _received('inv-b', 'bob', 'Bob Book'),
      ]
      ..sentInvitations = [_sent('inv-s', 'alice', 'My Book')];
    registerSafetyFakes(api);
  });

  tearDown(unregisterSafetyFakes);

  group('received invitations', () {
    Future<void> pumpInvitations(WidgetTester tester) async {
      useTallView(tester);
      await tester.pumpWidget(safetyApp(const InvitationsScreen()));
      await tester.pumpAndSettle();
    }

    testWidgets('fits a 320pt-wide phone with the menu and both buttons',
        (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await tester.pumpWidget(safetyApp(const InvitationsScreen()));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull, reason: 'no RenderFlex overflow');
      expect(find.byKey(const Key('user_safety_menu_alice')), findsOneWidget);
      expect(find.text('Accept'), findsWidgets);
      final menu = tester.getRect(find.byKey(const Key('user_safety_menu_alice')));
      expect(menu.right, lessThanOrEqualTo(320));
    });

    testWidgets('each one has Report and Block for the sender, and still '
        'Accept and Decline', (tester) async {
      await pumpInvitations(tester);
      expect(find.byKey(const Key('user_safety_menu_alice')), findsOneWidget);
      expect(find.byKey(const Key('user_safety_menu_bob')), findsOneWidget);
      expect(find.text('Accept'), findsNWidgets(2));
      expect(find.text('Decline'), findsNWidgets(2));
    });

    testWidgets('blocking the sender removes their invitation from both tabs',
        (tester) async {
      await pumpInvitations(tester);
      expect(find.text('Received (2)'), findsOneWidget);
      expect(find.text('Sent (1)'), findsOneWidget);

      // The server revokes the invitations; the quiet re-read reflects it.
      api.receivedInvitations.removeWhere((i) => i['id'] == 'inv-a');
      api.sentInvitations.clear();
      await chooseFromUserMenu(tester, 'alice', 'Block @alice');
      await confirmBlock(tester);

      expect(api.blockCalls, ['alice']);
      expect(find.text('@alice invited you'), findsNothing);
      expect(find.text('@bob invited you'), findsOneWidget);
      expect(find.text('Received (1)'), findsOneWidget);
      expect(find.text('Sent (0)'), findsOneWidget);
    });

    testWidgets('a UserBlocked event removes them without a refresh',
        (tester) async {
      await pumpInvitations(tester);
      final readsBefore = api.receivedInvitationCalls;

      // As the server does on a block: both directions revoked.
      api.receivedInvitations.removeWhere((i) => i['id'] == 'inv-a');
      api.sentInvitations.clear();
      await pumpWithMutation(tester, const UserBlocked(userId: 'alice'));

      expect(find.text('@alice invited you'), findsNothing);
      expect(find.text('@bob invited you'), findsOneWidget);
      expect(find.text('Sent (0)'), findsOneWidget);
      expect(api.receivedInvitationCalls, readsBefore + 1,
          reason: 'one quiet re-read, for email invitations');
    });

    testWidgets('the removal does not depend on the re-read succeeding',
        (tester) async {
      await pumpInvitations(tester);
      api.invitationsError = httpError(503);

      await pumpWithMutation(tester, const UserBlocked(userId: 'alice'));
      await tester.pumpAndSettle();

      expect(find.text('@alice invited you'), findsNothing);
      expect(find.text('Sent (0)'), findsOneWidget);
      expect(find.text('@bob invited you'), findsOneWidget);
      expect(find.text('Could not load invitations. Please try again.'),
          findsNothing, reason: 'a quiet re-read keeps what is on screen');
    });
  });

  group('invite link preview', () {
    Future<GoRouter> pumpPreview(WidgetTester tester) async {
      useTallView(tester);
      api.invitePreview = {
        'state': 'active',
        'resource_type': 'recipe_book',
        'resource_id': 'book-1',
        'resource_name': 'Shared Dinners',
        'role_offered': 'viewer',
        'created_by': userJson('carol', username: 'carol', name: 'Carol C'),
      };
      final router = GoRouter(
        initialLocation: '/home',
        routes: [
          GoRoute(
            path: '/home',
            builder: (_, _) => const Scaffold(body: Text('home')),
          ),
          GoRoute(
            path: '/invite/:token',
            builder: (_, state) =>
                InviteLinkPreviewScreen(token: state.pathParameters['token']!),
          ),
        ],
      );
      await tester.pumpWidget(
        safetyScope(MaterialApp.router(routerConfig: router)),
      );
      router.push('/invite/tok');
      await tester.pumpAndSettle();
      return router;
    }

    testWidgets('offers Report and Block for the link creator',
        (tester) async {
      await pumpPreview(tester);
      expect(find.text('Shared Dinners'), findsOneWidget);
      await tester.tap(find.byKey(const Key('user_safety_menu_carol')));
      await tester.pumpAndSettle();
      expect(find.text('Report @carol'), findsOneWidget);
      expect(find.text('Block @carol'), findsOneWidget);
    });

    testWidgets('blocking the creator leaves the preview', (tester) async {
      await pumpPreview(tester);
      await chooseFromUserMenu(tester, 'carol', 'Block @carol');
      await confirmBlock(tester);

      expect(api.blockCalls, ['carol']);
      expect(find.text('Shared Dinners'), findsNothing);
      expect(find.text('home'), findsOneWidget);
    });

    testWidgets('my own link shows no menu', (tester) async {
      useTallView(tester);
      api.invitePreview = {
        'state': 'active',
        'resource_name': 'Mine',
        'role_offered': 'viewer',
        'created_by': userJson('me', username: 'me'),
      };
      await tester.pumpWidget(
        safetyApp(const InviteLinkPreviewScreen(token: 't')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Mine'), findsOneWidget);
      expect(find.byKey(const Key('user_safety_menu_me')), findsNothing);
    });
  });
}
