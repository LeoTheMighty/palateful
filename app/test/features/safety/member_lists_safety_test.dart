// ugcrb2 — Report / Block from the member lists of a shared recipe book
// and a shared calendar. A block leaves membership alone (ugcrb1: shared
// spaces are unchanged), so the row stays after blocking.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:palateful/features/calendar/calendar_members_screen.dart';
import 'package:palateful/features/recipe_books/recipe_book_members_screen.dart';

import 'safety_harness.dart';

Finder _menuIn(String rowText) => find.descendant(
      of: find.widgetWithText(ListTile, rowText),
      matching: find.byType(PopupMenuButton<String>),
    );

void main() {
  late SafetyFakeApi api;

  setUp(() {
    api = SafetyFakeApi();
    registerSafetyFakes(api);
  });

  tearDown(unregisterSafetyFakes);

  group('recipe book members', () {
    setUp(() {
      api.recipeBook = {
        'id': 'book-1',
        'name': 'Family Book',
        'user_role': 'owner',
        'members': [
          {'user_id': 'me', 'name': 'Me Myself', 'role': 'owner'},
          {'user_id': 'bob', 'name': 'Bob B', 'role': 'editor'},
          {'user_id': 'cat', 'name': 'Cat C', 'role': 'viewer'},
        ],
      };
    });

    Future<void> pumpMembers(WidgetTester tester, {required String role, String meId = 'me'}) async {
      useTallView(tester);
      await tester.pumpWidget(safetyApp(
        RecipeBookMembersScreen(recipeBookId: 'book-1', userRole: role),
        meId: meId,
      ));
      await tester.pumpAndSettle();
    }

    testWidgets("owner: each member's menu has the role actions plus Report "
        'and Block', (tester) async {
      await pumpMembers(tester, role: 'owner');
      expect(_menuIn('Me Myself'), findsNothing);

      await tester.tap(_menuIn('Bob B'));
      await tester.pumpAndSettle();
      expect(find.text('Change to Viewer'), findsOneWidget);
      expect(find.text('Remove'), findsOneWidget);
      expect(find.text('Report Bob B'), findsOneWidget);
      expect(find.text('Block Bob B'), findsOneWidget);
    });

    testWidgets('owner: blocking a member keeps them in the list',
        (tester) async {
      await pumpMembers(tester, role: 'owner');
      await tester.tap(_menuIn('Bob B'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Block Bob B'));
      await tester.pumpAndSettle();
      expect(find.textContaining('stay shared'), findsOneWidget);
      await confirmBlock(tester);

      expect(api.blockCalls, ['bob']);
      expect(find.widgetWithText(ListTile, 'Bob B'), findsOneWidget);
      expect(find.text('Blocked Bob B'), findsOneWidget);
    });

    testWidgets('owner: Report from the member menu sends a user report',
        (tester) async {
      await pumpMembers(tester, role: 'owner');
      await tester.tap(_menuIn('Cat C'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Report Cat C'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('report_reason_harassment')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('report_send_button')));
      await tester.pumpAndSettle();
      expect(api.reportCalls.single['target_id'], 'cat');
      expect(api.reportCalls.single['target_type'], 'user');
    });

    testWidgets('viewer: Report and Block for everyone else, owner included, '
        'and no role actions', (tester) async {
      await pumpMembers(tester, role: 'viewer', meId: 'cat');
      expect(find.byKey(const Key('user_safety_menu_me')), findsOneWidget,
          reason: "the book's owner");
      expect(find.byKey(const Key('user_safety_menu_bob')), findsOneWidget);
      expect(find.byKey(const Key('user_safety_menu_cat')), findsNothing,
          reason: 'my own row');

      await tester.tap(find.byKey(const Key('user_safety_menu_bob')));
      await tester.pumpAndSettle();
      expect(find.text('Change to Viewer'), findsNothing);
      expect(find.text('Report Bob B'), findsOneWidget);
    });
  });

  group('calendar members', () {
    Map<String, dynamic> member(String id, String name, String role) => {
          'user_id': id,
          'name': name,
          'email': '$id@example.test',
          'role': role,
          'status': 'active',
          'invited_by_id': null,
          'created_at': '2026-12-01T10:00:00Z',  // age-independent — CalendarMember.createdAt is parsed and never read
        };

    Future<void> pumpCalendar(WidgetTester tester, {required String role, required String meId}) async {
      useTallView(tester);
      await tester.pumpWidget(safetyApp(
        CalendarMembersScreen(
          calendarId: 'cal-1',
          calendarName: 'Dinners',
          userRole: role,
        ),
        meId: meId,
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('editor: another editor listed first still gets Report and '
        'Block, and I get Leave', (tester) async {
      // The old self heuristic picked the first row with my role — Zed.
      api.calendarMembers = [
        member('own', 'Olive Owner', 'owner'),
        member('zed', 'Zed Z', 'editor'),
        member('me', 'Me Myself', 'editor'),
      ];
      await pumpCalendar(tester, role: 'editor', meId: 'me');

      expect(find.byKey(const Key('user_safety_menu_zed')), findsOneWidget);
      expect(find.byKey(const Key('user_safety_menu_own')), findsOneWidget);
      expect(find.byKey(const Key('user_safety_menu_me')), findsNothing);
      expect(
        find.descendant(
          of: find.widgetWithText(ListTile, 'Me Myself'),
          matching: find.text('Leave'),
        ),
        findsOneWidget,
      );
      expect(find.text('Leave'), findsOneWidget);
    });

    testWidgets("owner: each member's menu has Promote/Remove plus Report "
        'and Block', (tester) async {
      api.calendarMembers = [
        member('me', 'Me Myself', 'owner'),
        member('zed', 'Zed Z', 'editor'),
      ];
      await pumpCalendar(tester, role: 'owner', meId: 'me');
      await tester.tap(_menuIn('Zed Z'));
      await tester.pumpAndSettle();
      expect(find.text('Promote to Owner'), findsOneWidget);
      expect(find.text('Report Zed Z'), findsOneWidget);
      await tester.tap(find.text('Block Zed Z'));
      await tester.pumpAndSettle();
      await confirmBlock(tester);
      expect(api.blockCalls, ['zed']);
      expect(find.widgetWithText(ListTile, 'Zed Z'), findsOneWidget);
    });
  });
}
