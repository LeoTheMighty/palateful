// The Add Recipe sheet's audio tile imports an audio FILE. Nothing in the
// app records, and app/ios/Runner/Info.plist declares no microphone or
// speech-recognition permission (Leo, 2026-12-17). So the tile must not
// promise recording, or a reviewer will look for a feature that does not
// exist. If recording is ever built, it needs the permission keys back and
// a new test, not an edit to this one.

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:palateful/features/recipes/add_recipe/add_recipe_sheet.dart';
import 'package:palateful/features/recipes/add_recipe/models/import_batch.dart';
import 'package:palateful/features/recipes/add_recipe/state/import_batches_provider.dart';

/// Keeps the live-import strip in its loading state (it renders nothing),
/// so the sheet needs no API client.
class _IdleImportBatches extends ImportBatchesNotifier {
  @override
  Future<ImportBatchesState> build() => Completer<ImportBatchesState>().future;
}

void main() {
  testWidgets('the audio tile offers an audio file and never recording',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [importBatchesProvider.overrideWith(_IdleImportBatches.new)],
        child: const MaterialApp(home: Scaffold(body: AddRecipeSheet())),
      ),
    );

    await tester.tap(find.text('More Options'));
    await tester.pumpAndSettle();

    expect(find.text('Audio File'), findsOneWidget);
    expect(find.text('Import a recipe from an audio recording'), findsOneWidget);
    expect(find.text('Voice Memo'), findsNothing);
    // "Record" as an offer (the old "Record or import a voice recording"),
    // not the noun inside "an audio recording".
    expect(find.textContaining(RegExp(r'\b[Rr]ecord\b')), findsNothing);
    expect(find.byIcon(Icons.mic), findsNothing);
  });
}
