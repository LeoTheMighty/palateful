// The Delete account screen is the one place a user decides something
// irreversible on our word alone, and it is what App Review reads. Each
// sentence pinned here is a claim about code or infrastructure; the code
// path behind each is listed in
// `_devx/workstreams/account-deletion/decisions/2026-12-11-screen-copy-claims.md`.
// Change the copy and that table together.
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:palateful/features/profile/delete_account_screen.dart';

Future<void> _pump(WidgetTester tester) async {
  await tester.pumpWidget(
    const ProviderScope(child: MaterialApp(home: DeleteAccountScreen())),
  );
  await tester.pumpAndSettle();
}

Finder _says(String phrase) => find.textContaining(phrase);

void main() {
  testWidgets('photos and uploads are not claimed deleted: storage keeps copies',
      (tester) async {
    await _pump(tester);
    // parser buckets are versioned with no prod lifecycle, and the purge
    // writes delete markers; the copy survives (until PR #160 is applied,
    // with no end date).
    expect(_says('including photos'), findsNothing);
    expect(_says('our file storage keeps copies'), findsOneWidget);
  });

  testWidgets('cooking history in shared spaces is listed as staying', (tester) async {
    await _pump(tester);
    // cooking_logs has no user column: a log in a surviving pantry stays.
    expect(_says('cooking history you added'), findsOneWidget);
  });

  testWidgets('what survives without an end date says so', (tester) async {
    await _pump(tester);
    expect(_says('fingerprint of your sign-in ID'), findsOneWidget);
    expect(_says('We keep it.'), findsOneWidget);
    // ugcrb1: a report snapshots its target in `context`, which has no FK.
    expect(_says('Reports other people made about you'), findsOneWidget);
    expect(_says("Deleting your account here doesn't delete them."), findsOneWidget);
  });
}
