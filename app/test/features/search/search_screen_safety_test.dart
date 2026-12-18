// ugcrb2 — Report / Block from search: user results and public recipes.
// A block hides each user from the other's search server-side (ugcrb1);
// the screen drops them from the results already on screen.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:palateful/core/state/mutation_bus.dart';
import 'package:palateful/features/search/search_screen.dart';

import '../../helpers/mutation_bus_test_helper.dart';
import '../safety/safety_harness.dart';

Map<String, dynamic> _publicRecipe(String id, String name, String ownerId) => {
      'id': id,
      'name': name,
      'recipe_book_id': 'book-$ownerId',
      'recipe_book_name': 'Their book',
      'ingredients': <String>[],
      'owner': {'id': ownerId, 'username': ownerId, 'picture': null},
    };

void main() {
  late SafetyFakeApi api;

  setUp(() {
    api = SafetyFakeApi()
      ..searchData = {
        'my_recipes': <dynamic>[],
        'my_meals': <dynamic>[],
        'public_recipes': [
          _publicRecipe('r-alice', 'Alice Stew', 'alice'),
          _publicRecipe('r-bob', 'Bob Soup', 'bob'),
          _publicRecipe('r-mine', 'My Public Pie', 'me'),
        ],
        'users': [
          {'id': 'alice', 'username': 'alice', 'name': 'Alice A', 'friendship_status': 'none'},
          {'id': 'bob', 'username': 'bob', 'name': 'Bob B', 'friendship_status': 'friends'},
        ],
      };
    registerSafetyFakes(api);
  });

  tearDown(unregisterSafetyFakes);

  Future<void> search(WidgetTester tester) async {
    useTallView(tester);
    await tester.pumpWidget(safetyApp(const SearchScreen()));
    await tester.enterText(find.byType(TextField), 'stew');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
  }

  group('user results', () {
    testWidgets('each row has Report and Block', (tester) async {
      await search(tester);
      expect(find.byKey(const Key('user_safety_menu_alice')), findsOneWidget);
      expect(find.byKey(const Key('user_safety_menu_bob')), findsOneWidget);

      await tester.tap(find.byKey(const Key('user_safety_menu_alice')));
      await tester.pumpAndSettle();
      expect(find.text('Report @alice'), findsOneWidget);
      expect(find.text('Block @alice'), findsOneWidget);
    });

    testWidgets('blocking from the row removes the person and their recipes',
        (tester) async {
      await search(tester);
      await chooseFromUserMenu(tester, 'alice', 'Block @alice');
      await confirmBlock(tester);

      expect(api.blockCalls, ['alice']);
      expect(find.text('@alice'), findsNothing);
      expect(find.text('Alice Stew'), findsNothing);
      expect(find.text('@bob'), findsOneWidget);
      expect(find.text('Bob Soup'), findsOneWidget);
    });

    testWidgets('a UserBlocked event prunes results without a new search',
        (tester) async {
      await search(tester);
      expect(find.text('@bob'), findsOneWidget);

      await pumpWithMutation(tester, const UserBlocked(userId: 'bob'));

      expect(find.text('@bob'), findsNothing);
      expect(find.text('Bob Soup'), findsNothing);
      expect(find.text('@alice'), findsOneWidget);
      expect(find.text('Alice Stew'), findsOneWidget);
    });

    testWidgets('reporting a user sends a user report', (tester) async {
      await search(tester);
      await chooseFromUserMenu(tester, 'bob', 'Report @bob');
      await tester.tap(find.byKey(const Key('report_reason_spam')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('report_send_button')));
      await tester.pumpAndSettle();
      expect(api.reportCalls.single,
          containsPair('target_type', 'user'));
      expect(api.reportCalls.single, containsPair('target_id', 'bob'));
    });
  });

  testWidgets('people and public-recipe rows fit a 320pt-wide phone',
      (tester) async {
    useNarrowView(tester);
    await tester.pumpWidget(safetyApp(const SearchScreen()));
    await tester.enterText(find.byType(TextField), 'stew');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'no RenderFlex overflow');
    expect(find.byKey(const Key('public_recipe_menu_r-alice')), findsOneWidget);
  });

  group('public recipes', () {
    testWidgets('Report recipe sends a recipe report', (tester) async {
      await search(tester);
      await tester.tap(find.byKey(const Key('public_recipe_menu_r-alice')));
      await tester.pumpAndSettle();
      expect(find.text('Report recipe'), findsOneWidget);
      expect(find.text('Report @alice'), findsOneWidget);
      expect(find.text('Block @alice'), findsOneWidget);

      await tester.tap(find.text('Report recipe'));
      await tester.pumpAndSettle();
      expect(find.text('Report "Alice Stew"'), findsOneWidget);
      await tester.tap(find.byKey(const Key('report_reason_inappropriate')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('report_send_button')));
      await tester.pumpAndSettle();

      expect(api.reportCalls.single, {
        'target_type': 'recipe',
        'target_id': 'r-alice',
        'reason': 'inappropriate',
        'details': null,
      });
    });

    testWidgets('blocking the owner from a recipe removes their recipes',
        (tester) async {
      await search(tester);
      await tester.tap(find.byKey(const Key('public_recipe_menu_r-bob')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Block @bob'));
      await tester.pumpAndSettle();
      await confirmBlock(tester);

      expect(api.blockCalls, ['bob']);
      expect(find.text('Bob Soup'), findsNothing);
      expect(find.text('@bob'), findsNothing);
    });

    testWidgets('my own public recipe offers no Report/Block of me',
        (tester) async {
      await search(tester);
      await tester.tap(find.byKey(const Key('public_recipe_menu_r-mine')));
      await tester.pumpAndSettle();
      expect(find.text('Report recipe'), findsOneWidget);
      expect(find.text('Block @me'), findsNothing);
      expect(find.text('Report @me'), findsNothing);
    });
  });
}
