// ugcrb2 — Report is reachable from a recipe shared by someone else: the
// recipe detail overflow menu offers "Report recipe" when the recipe's
// book is one I belong to but do not own, and not on my own recipes.

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:palateful/features/recipe_books/providers/recipe_books_provider.dart';
import 'package:palateful/features/recipes/recipe_detail_screen.dart';
import 'package:dio/dio.dart';

import '../safety/safety_harness.dart';

class _RecipeApi extends SafetyFakeApi {
  @override
  Future<Response> getRecipe(String recipeId,
          {bool debug = false, List<String>? include}) async =>
      fakeResponse({
        'id': recipeId,
        'name': 'Their Stew',
        'ingredients': <dynamic>[],
        'notes': <dynamic>[],
        'is_favorite': false,
        'servings': 2,
        'recipe_book_id': 'book-1',
        'recipe_book_name': 'Their Book',
        'can_edit': false,
      });
}

void main() {
  late _RecipeApi api;

  setUp(() {
    api = _RecipeApi();
    registerSafetyFakes(api);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
    unregisterSafetyFakes();
  });

  Future<ProviderContainer> openRecipe(
    WidgetTester tester, {
    required String myRoleInBook,
  }) async {
    useTallView(tester);
    final container = ProviderContainer(overrides: [
      recipeBooksProvider.overrideWith((ref) async => [
            {'id': 'book-1', 'name': 'Their Book', 'user_role': myRoleInBook},
          ]),
    ]);
    final router = GoRouter(
      initialLocation: '/recipes/r1',
      routes: [
        GoRoute(
          path: '/recipes/:id',
          builder: (_, state) =>
              RecipeDetailScreen(recipeId: state.pathParameters['id']!),
        ),
      ],
    );
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(routerConfig: router),
    ));
    await tester.pumpAndSettle();
    return container;
  }

  Future<void> openOverflow(WidgetTester tester) async {
    await tester.tap(find.byType(PopupMenuButton<String>).first);
    await tester.pumpAndSettle();
  }

  testWidgets("someone else's book: Report recipe sends a recipe report",
      (tester) async {
    final container = await openRecipe(tester, myRoleInBook: 'viewer');
    expect(find.text('Their Stew'), findsWidgets);

    await openOverflow(tester);
    expect(find.text('Report recipe'), findsOneWidget);
    await tester.tap(find.text('Report recipe'));
    await tester.pumpAndSettle();

    expect(find.text('Report "Their Stew"'), findsOneWidget);
    await tester.tap(find.byKey(const Key('report_reason_spam')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('report_send_button')));
    await tester.pumpAndSettle();

    expect(api.reportCalls.single, {
      'target_type': 'recipe',
      'target_id': 'r1',
      'reason': 'spam',
      'details': null,
    });
    expect(find.text('Report sent to the Palateful team.'), findsOneWidget);
    container.dispose();
  });

  testWidgets('an editor of a shared book can report too', (tester) async {
    final container = await openRecipe(tester, myRoleInBook: 'editor');
    await openOverflow(tester);
    expect(find.text('Report recipe'), findsOneWidget);
    container.dispose();
  });

  testWidgets('my own book: no Report recipe', (tester) async {
    final container = await openRecipe(tester, myRoleInBook: 'owner');
    await openOverflow(tester);
    expect(find.text('Add to Cart'), findsOneWidget, reason: 'menu is open');
    expect(find.text('Report recipe'), findsNothing);
    container.dispose();
  });
}
