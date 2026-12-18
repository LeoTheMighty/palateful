import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:palateful/core/ai_consent/ai_consent.dart';
import 'package:palateful/features/ai_consent/ai_consent_gate.dart';
import 'package:palateful/features/ai_consent/ai_consent_screen.dart';
import 'package:palateful/features/chat/chat_provider.dart';
import 'package:palateful/features/chat/chat_screen.dart';
import 'package:palateful/features/chat/chat_service.dart';
import 'package:palateful/features/recipes/add_recipe/audio_import_screen.dart';
import 'package:palateful/features/recipes/add_recipe/photo_capture_screen.dart';
import 'package:palateful/features/recipes/add_recipe/receive_import_screen.dart';
import 'package:palateful/features/recipes/add_recipe/share_import_screen.dart';
import 'package:palateful/features/recipes/add_recipe/url_import_screen.dart';
import 'package:palateful/features/recipes/add_recipe/video_file_import_screen.dart';
import 'package:palateful/features/search/search_screen.dart';

import 'ai_consent_test_support.dart';

/// aicns2 — the declined state at every AI entry point the app has.
///
/// Walks aicns1's inventory (`docs/AI_CONSENT.md`), app side: chat (open +
/// send), photo / voice-memo / video imports, link imports (a social-video
/// link refused up front; a page with no structured data failing per
/// item), the share-extension landing, the Imports-tab Retry, and smart
/// search. Each shows an explanation and a path to Settings — never
/// "something went wrong", never a raw `DioException`.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late RecordingApiClient api;
  late StubAuthService auth;

  setUp(() {
    api = RecordingApiClient(server: FakeConsentServer(status: 'declined'));
    auth = StubAuthService(aiConsent: declinedState);
    registerFakes(api: api, auth: auth);
  });
  tearDown(unregisterFakes);

  /// Mount [home] at `/under-test` inside the consent router so `Open
  /// Settings` (→ `/profile`) and `/ai-consent` are observable.
  Future<GoRouter> pumpScreen(WidgetTester tester, Widget home,
      {String path = '/under-test'}) async {
    final router = consentTestRouter(
      initialLocation: '/',
      extraRoutes: [GoRoute(path: path, builder: (_, _) => home)],
    );
    await tester.pumpWidget(
      ProviderScope(child: MaterialApp.router(routerConfig: router)),
    );
    await tester.pump();
    router.go(path);
    await settle(tester);
    return router;
  }

  final offCopy = find.textContaining('AI features are off');
  final settingsButton = find.text(kOpenAiSettingsLabel);
  final settingsLink = find.text('Settings');
  final generic = find.textContaining('went wrong');
  final rawError = find.textContaining('DioException');

  group('ensureAiConsent (before the call)', () {
    testWidgets('declined → dialog with the explanation and Open Settings',
        (tester) async {
      late BuildContext ctx;
      bool? allowed;
      await pumpScreen(
        tester,
        Builder(builder: (c) {
          ctx = c;
          return const Scaffold(body: Text('SCREEN'));
        }),
      );
      ensureAiConsent(ctx, feature: 'Importing from photos')
          .then((v) => allowed = v);
      await settle(tester);

      expect(find.text(kAiFeaturesOffTitle), findsOneWidget);
      expect(find.text(aiFeaturesOffMessage('Importing from photos')),
          findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
      await tester.tap(settingsButton);
      await settle(tester);
      expect(allowed, isFalse);
      expect(find.text('PROFILE'), findsOneWidget);
    });

    testWidgets('granted → true with nothing shown; unknown → the server '
        'decides (true)', (tester) async {
      late BuildContext ctx;
      await pumpScreen(
        tester,
        Builder(builder: (c) {
          ctx = c;
          return const Scaffold(body: Text('SCREEN'));
        }),
      );
      auth.updateAiConsentState(grantedState);
      expect(await ensureAiConsent(ctx, feature: 'X'), isTrue);
      auth.updateAiConsentState(null);
      expect(await ensureAiConsent(ctx, feature: 'X'), isTrue);
      await settle(tester);
      expect(find.text(kAiFeaturesOffTitle), findsNothing);
    });

    testWidgets('a stale grant (needs_prompt) opens the consent screen',
        (tester) async {
      auth.updateAiConsentState(aiState('granted', version: '2025-01-01'));
      late BuildContext ctx;
      await pumpScreen(
        tester,
        Builder(builder: (c) {
          ctx = c;
          return const Scaffold(body: Text('SCREEN'));
        }),
      );
      expect(await ensureAiConsent(ctx, feature: 'X'), isFalse);
      await settle(tester);
      expect(find.byType(AiConsentScreen), findsOneWidget);
    });
  });

  group('handleAiConsentError (after the server refused)', () {
    testWidgets('typed 403 → explanation; needs_prompt → the screen; other '
        'errors untouched', (tester) async {
      late BuildContext ctx;
      await pumpScreen(
        tester,
        Builder(builder: (c) {
          ctx = c;
          return const Scaffold(body: Text('SCREEN'));
        }),
      );
      bool? handled;
      handleAiConsentError(ctx, consentRequired(), feature: 'The AI assistant')
          .then((v) => handled = v);
      await settle(tester);
      expect(find.text(kAiFeaturesOffTitle), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await settle(tester);
      expect(handled, isTrue);

      expect(
        await handleAiConsentError(
            ctx, apiFailure(500, errorCode: 1), feature: 'X'),
        isFalse,
      );
      expect(await handleAiConsentError(ctx, StateError('x'), feature: 'X'),
          isFalse);
      await settle(tester);
      expect(find.text(kAiFeaturesOffTitle), findsNothing);

      expect(
        await handleAiConsentError(ctx, consentRequired(needsPrompt: true),
            feature: 'X'),
        isTrue,
      );
      await settle(tester);
      expect(find.byType(AiConsentScreen), findsOneWidget);
    });
  });

  group('chat', () {
    testWidgets('a refused send shows the explanation + Settings in the '
        'thread, not an error string', (tester) async {
      final router = consentTestRouter(
        initialLocation: '/',
        extraRoutes: [
          GoRoute(
            path: '/chat/:id',
            builder: (_, s) => ChatScreen(threadId: s.pathParameters['id']!),
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            chatServiceProvider.overrideWithValue(
                _RefusingChatService(error: consentRequired())),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pump();
      router.go('/chat/t1');
      await settle(tester);
      expect(find.text('AI Assistant'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'what can I cook?');
      await tester.tap(find.byIcon(Icons.send));
      await settle(tester);

      expect(find.text(aiFeaturesOffMessage('The AI assistant')),
          findsOneWidget);
      expect(settingsButton, findsOneWidget);
      expect(find.textContaining('Error:'), findsNothing);
      expect(rawError, findsNothing);

      await tester.tap(settingsButton);
      await settle(tester);
      expect(find.text('PROFILE'), findsOneWidget);
    });

    testWidgets('an SSE error event coded AI_CONSENT_REQUIRED renders the same',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            chatServiceProvider.overrideWithValue(_RefusingChatService(
              events: [
                ErrorEvent('AI features are turned off',
                    code: kAiConsentRequiredStringCode),
              ],
            )),
          ],
          child: const MaterialApp(home: ChatScreen(threadId: 't1')),
        ),
      );
      await settle(tester);
      await tester.enterText(find.byType(TextField), 'hi');
      await tester.tap(find.byIcon(Icons.send));
      await settle(tester);
      expect(offCopy, findsOneWidget);
      expect(settingsButton, findsOneWidget);
      expect(find.textContaining('Error:'), findsNothing);
    });

    testWidgets('an untyped error still reads as an error (control)',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            chatServiceProvider.overrideWithValue(
                _RefusingChatService(events: [ErrorEvent('model busy')])),
          ],
          child: const MaterialApp(home: ChatScreen(threadId: 't1')),
        ),
      );
      await settle(tester);
      await tester.enterText(find.byType(TextField), 'hi');
      await tester.tap(find.byIcon(Icons.send));
      await settle(tester);
      expect(find.text('Error: model busy'), findsOneWidget);
      expect(offCopy, findsNothing);
    });
  });

  group('AI-only import screens show the declined state up front', () {
    testWidgets('voice memo', (tester) async {
      await pumpScreen(tester, const AudioImportScreen(recipeBookId: 'b1'));
      expect(offCopy, findsOneWidget);
      expect(find.textContaining('voice memo'), findsWidgets);
      expect(settingsLink, findsOneWidget);
      expect(generic, findsNothing);

      // And disappears when consent is granted (back from Settings).
      auth.updateAiConsentState(grantedState);
      await settle(tester);
      expect(offCopy, findsNothing);
    });

    testWidgets('video file', (tester) async {
      await pumpScreen(
          tester, const VideoFileImportScreen(recipeBookId: 'b1'));
      expect(offCopy, findsOneWidget);
      expect(find.textContaining('video'), findsWidgets);
      expect(settingsLink, findsOneWidget);
    });

    testWidgets('photos', (tester) async {
      await pumpScreen(tester, const PhotoCaptureScreen(recipeBookId: 'book-1'));
      expect(offCopy, findsOneWidget);
      expect(find.textContaining('photos'), findsWidgets);
      expect(settingsLink, findsOneWidget);

      await tester.tap(settingsLink);
      await settle(tester);
      expect(find.text('PROFILE'), findsOneWidget);
    });

    testWidgets('none of them shows it when consent is granted (control)',
        (tester) async {
      auth.updateAiConsentState(grantedState);
      await pumpScreen(tester, const AudioImportScreen(recipeBookId: 'b1'));
      expect(offCopy, findsNothing);
      await pumpScreen(
          tester, const VideoFileImportScreen(recipeBookId: 'b1'));
      expect(offCopy, findsNothing);
      await pumpScreen(tester, const PhotoCaptureScreen(recipeBookId: 'book-1'));
      expect(offCopy, findsNothing);
    });
  });

  group('link import', () {
    Future<void> importUrl(WidgetTester tester, String url) async {
      await pumpScreen(tester, const UrlImportScreen(recipeBookId: 'book-1'));
      await tester.enterText(find.byType(TextField).first, url);
      await tester.tap(find.text('Import Recipe'));
      await settle(tester);
    }

    testWidgets('a social-video link refused up front explains + Settings',
        (tester) async {
      api = RecordingApiClient(startImportError: consentRequired());
      registerFakes(api: api, auth: auth);
      await importUrl(tester, 'https://www.tiktok.com/@x/video/1');

      expect(api.startImportCalls, 1);
      expect(find.textContaining('video link'), findsOneWidget);
      expect(offCopy, findsOneWidget);
      expect(settingsLink, findsOneWidget);
      expect(find.text('Paste recipe text instead'), findsOneWidget);
      expect(find.text('Could not start import. Please try again.'),
          findsNothing);
    });

    testWidgets('a page with no structured data failing per item explains',
        (tester) async {
      api = RecordingApiClient(
        importJobStatus: 'failed',
        importItems: [
          {
            'id': 'item-1',
            'status': 'failed',
            'error_code': kAiConsentRequiredStringCode,
            'error_message': 'This feature sends your content to an AI '
                'service, and AI features are turned off for your account.',
          },
        ],
      );
      registerFakes(api: api, auth: auth);
      await importUrl(tester, 'https://example.com/no-jsonld');
      // The screen polls the job every 2 s.
      await tester.pump(const Duration(seconds: 2));
      await settle(tester);

      expect(find.text(kAiConsentPageNeedsAiMessage), findsOneWidget);
      expect(settingsLink, findsOneWidget);
      expect(find.text('Paste recipe text instead'), findsOneWidget);
      expect(find.textContaining('Recipe extraction failed'), findsNothing);
    });

    testWidgets('an unrelated item failure keeps its own copy (control)',
        (tester) async {
      api = RecordingApiClient(
        importJobStatus: 'failed',
        importItems: [
          {
            'id': 'item-1',
            'status': 'failed',
            'error_code': 'NO_RECIPE_CONTENT',
            'error_message': 'No recipe here.',
          },
        ],
      );
      registerFakes(api: api, auth: auth);
      await importUrl(tester, 'https://example.com/blog');
      await tester.pump(const Duration(seconds: 2));
      await settle(tester);
      expect(find.text('No recipe here.'), findsOneWidget);
      expect(offCopy, findsNothing);
    });
  });

  group('share-sheet import (web/Android share target)', () {
    testWidgets('a refused start shows the explanation, Settings, no Retry',
        (tester) async {
      api = RecordingApiClient(startImportError: consentRequired());
      registerFakes(api: api, auth: auth);
      await pumpScreen(
        tester,
        const ShareImportScreen(initialUrl: 'https://www.tiktok.com/@x/v/1'),
      );
      await settle(tester);

      expect(api.startImportCalls, 1);
      expect(offCopy, findsOneWidget);
      expect(settingsButton, findsOneWidget);
      expect(find.text('Retry'), findsNothing);
      expect(generic, findsNothing);

      await tester.tap(settingsButton);
      await settle(tester);
      expect(find.text('PROFILE'), findsOneWidget);
    });

    testWidgets('an item failing for consent explains; an unrelated one '
        'keeps Retry (control)', (tester) async {
      api = RecordingApiClient(
        importJobStatus: 'failed',
        importItems: [
          {
            'id': 'item-1',
            'status': 'failed',
            'error_code': kAiConsentRequiredStringCode,
          },
        ],
      );
      registerFakes(api: api, auth: auth);
      await pumpScreen(
        tester,
        const ShareImportScreen(initialUrl: 'https://example.com/r'),
      );
      await tester.pump(const Duration(seconds: 5));
      await settle(tester);
      expect(find.text(kAiConsentPageNeedsAiMessage), findsOneWidget);
      expect(find.text('Retry'), findsNothing);

      api = RecordingApiClient(
        importJobStatus: 'failed',
        importItems: [
          {'id': 'item-1', 'status': 'failed', 'error_code': 'OTHER'},
        ],
      );
      registerFakes(api: api, auth: auth);
      await pumpScreen(
        tester,
        const ShareImportScreen(initialUrl: 'https://example.com/r2'),
      );
      await tester.pump(const Duration(seconds: 5));
      await settle(tester);
      expect(find.text('Retry'), findsOneWidget);
      expect(offCopy, findsNothing);
    });
  });

  group('share-extension landing (receive)', () {
    testWidgets('a refused URL import shows the declined card with Settings '
        'and no Retry', (tester) async {
      api = RecordingApiClient(startImportError: consentRequired());
      registerFakes(api: api, auth: auth);
      final url = Uri.encodeComponent('https://www.instagram.com/reel/abc/');
      await pumpScreen(
        tester,
        const SizedBox.shrink(),
      );
      final router = consentTestRouter(
        initialLocation: '/recipes/add/receive?url=$url&book_id=b1',
        extraRoutes: [
          GoRoute(
            path: '/recipes/add/receive',
            builder: (_, s) => ReceiveImportScreen(
              url: s.uri.queryParameters['url'],
              bookId: s.uri.queryParameters['book_id'],
            ),
          ),
          GoRoute(path: '/activity', builder: (_, _) => stubPage('ACTIVITY')),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(child: MaterialApp.router(routerConfig: router)),
      );
      await tester.pump();
      // The card dwells 600 ms before resolving.
      await tester.pump(const Duration(milliseconds: 700));
      await settle(tester);

      expect(api.startImportCalls, 1);
      expect(offCopy, findsOneWidget);
      expect(settingsButton, findsOneWidget);
      expect(find.text('Retry'), findsNothing);
      expect(generic, findsNothing);
      expect(find.byIcon(Icons.error_outline), findsNothing);

      await tester.tap(settingsButton);
      await settle(tester);
      expect(find.text('PROFILE'), findsOneWidget);
    });
  });

  group('Imports tab Retry', () {
    testWidgets('the snackbar form names the feature and offers Settings',
        (tester) async {
      late BuildContext ctx;
      await pumpScreen(
        tester,
        Builder(builder: (c) {
          ctx = c;
          return const Scaffold(body: Text('SCREEN'));
        }),
      );
      showAiFeaturesOffSnackBar(ctx, feature: 'Retrying this import');
      await settle(tester);
      expect(find.text(aiFeaturesOffMessage('Retrying this import')),
          findsOneWidget);
      await tester.tap(settingsLink);
      await settle(tester);
      expect(find.text('PROFILE'), findsOneWidget);
    });
  });

  group('smart search', () {
    testWidgets('declined: results still come back, with the one-line notice',
        (tester) async {
      api = RecordingApiClient(
        server: FakeConsentServer(status: 'declined'),
        searchHits: [
          {'id': 'r1', 'name': 'Tomato soup', 'recipe_book_id': 'b1'},
        ],
      );
      registerFakes(api: api, auth: auth);
      await pumpScreen(tester, const SearchScreen());
      await tester.enterText(find.byType(TextField), 'soup');
      await tester.pump(const Duration(milliseconds: 350)); // debounce
      await settle(tester);

      expect(api.searchCalls, 1);
      expect(find.text('Tomato soup'), findsOneWidget);
      expect(find.text(kSmartSearchOffMessage), findsOneWidget);
      expect(settingsLink, findsOneWidget);
      expect(find.textContaining('Search failed'), findsNothing);

      // Granting (back from Settings) clears it without a new search.
      auth.updateAiConsentState(grantedState);
      await settle(tester);
      expect(find.text(kSmartSearchOffMessage), findsNothing);
      expect(api.searchCalls, 1);
    });

    testWidgets('granted: no notice (control)', (tester) async {
      auth.updateAiConsentState(grantedState);
      await pumpScreen(tester, const SearchScreen());
      await tester.enterText(find.byType(TextField), 'soup');
      await tester.pump(const Duration(milliseconds: 350));
      await settle(tester);
      expect(find.text(kSmartSearchOffMessage), findsNothing);
    });
  });
}

/// `ChatService` whose thread exists and whose `sendMessage` either throws
/// [error] before the stream opens (the typed 403) or yields [events].
class _RefusingChatService extends ChatService {
  _RefusingChatService({this.error, this.events = const []}) : super(Dio());

  final Object? error;
  final List<ChatEvent> events;

  @override
  Future<(ChatThread, List<ChatMessage>)> getThread(String threadId) async =>
      (
        ChatThread(id: threadId, createdAt: DateTime(2026), messageCount: 0),
        <ChatMessage>[],
      );

  @override
  Stream<ChatEvent> sendMessage(String threadId, String text,
      {String? recipeContext}) async* {
    final err = error;
    if (err != null) throw err;
    for (final e in events) {
      yield e;
    }
  }
}
