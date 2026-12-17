import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:get_it/get_it.dart';
import 'activity_routes.dart';
import '../di/injection.dart';
import '../services/auth_service.dart';
import '../services/client_latency_ingest.dart';
import '../services/error_reporter.dart';
import '../services/perf_navigator_observer.dart';
import '../../features/ai_consent/ai_consent_screen.dart';
import '../../features/auth/login_screen.dart';
import '../../features/home/home_screen.dart';
import '../../features/onboarding/onboarding_welcome_screen.dart';
import '../../features/onboarding/onboarding_notification_permission_screen.dart';
import '../../features/onboarding/onboarding_start_screen.dart';
import '../../features/activity/activity_screen.dart';
import '../../features/recipe_books/archived_recipe_books_screen.dart';
import '../../features/recipe_books/recipe_book_members_screen.dart';
import '../../features/recipe_books/recipe_books_screen.dart';
import '../../features/recipe_books/recipe_book_detail_screen.dart';
import '../../features/meals/meal_detail_screen.dart';
import '../../features/meals/meal_edit_screen.dart';
import '../../features/recipes/recipe_detail_screen.dart';
import '../../features/recipes/archived_recipes_screen.dart';
import '../../features/recipes/favorites_screen.dart';
import '../../features/recipes/cook_mode/cook_mode_screen.dart';
import '../../features/recipes/cook_mode/meal/meal_cook_mode_screen.dart';
import '../../features/recipes/edit_recipe_screen.dart';
import '../../features/recipes/add_recipe/recipe_wizard_screen.dart';
import '../../features/recipes/add_recipe/photo_capture_screen.dart';
import '../../features/recipes/add_recipe/bulk_url_import_screen.dart';
import '../../features/recipes/add_recipe/file_import_screen.dart';
import '../../features/recipes/add_recipe/import_item_review_screen.dart';
import '../../features/recipes/add_recipe/import_review_list_screen.dart';
import '../../features/recipes/add_recipe/share_import_screen.dart';
import '../../features/recipes/add_recipe/audio_import_screen.dart';
import '../../features/recipes/add_recipe/pdf_import_screen.dart';
import '../../features/recipes/add_recipe/receive_import_screen.dart';
import '../../features/recipes/add_recipe/spreadsheet_import_screen.dart';
import '../../features/recipes/add_recipe/text_paste_import_screen.dart';
import '../../features/recipes/add_recipe/url_import_screen.dart';
import '../../features/recipes/add_recipe/video_file_import_screen.dart';
import '../../features/recipes/recipe_version_diff_screen.dart';
import '../../features/recipes/recipe_version_history_screen.dart';
import '../../features/search/search_screen.dart';
import '../../features/cart/cart_screen.dart';
import '../../features/shopping_cart/screens/shopping_list_screen.dart';
import '../../features/calendar/calendar_members_screen.dart';
import '../../features/calendar/calendar_screen.dart';
import '../../features/calendar/meal_detail_screen.dart' as calendar_detail;
import '../../features/pantry/screens/pantry_editor_screen.dart';
import '../../features/pantry/screens/pantry_list_screen.dart';
import '../../features/invitations/invitations_screen.dart';
import '../../features/invitations/invite_link_preview_screen.dart';
import '../../features/meals/public_meal_screen.dart';
import '../../features/recipes/public_recipe_screen.dart';
import '../../features/admin/admin_dashboard_screen.dart';
import '../../features/admin/admin_dev_request_new_screen.dart';
import '../../features/admin/admin_feedback_screen.dart';
import '../../features/admin/admin_logs_screen.dart';
import '../../features/admin/admin_metrics_screen.dart';
import '../../features/admin/admin_errors_screen.dart';
import '../../features/admin/admin_error_detail_screen.dart';
import '../../features/admin/admin_users_screen.dart';
import '../../features/chat/chat_screen.dart';
import '../../features/about/why_we_are_free_page.dart';
import '../../features/profile/delete_account_screen.dart';
import '../../features/profile/notification_preferences_screen.dart';
import '../../features/profile/profile_screen.dart';
import '../../features/profile/recurring_plans/recurring_plans_screen.dart';
import '../../features/profile/shared_calendars_screen.dart';
import '../../features/safety/blocked_users_screen.dart';
import '../../shared/widgets/scaffold_with_bottom_nav.dart';
import 'page_transitions.dart';

/// Navigation keys for each bottom nav branch
final _rootNavigatorKey = GlobalKey<NavigatorState>();

/// Public accessor for the root navigator key (used by PushNotificationService).
GlobalKey<NavigatorState> get rootNavigatorKey => _rootNavigatorKey;
final _homeNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'home');
final _activityNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'activity');
final _cartNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'cart');
final _calendarNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'calendar');
final _profileNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'profile');

/// App router configuration - lazily initialized
GoRouter? _router;

/// Reset the router singleton (useful for hot restart in debug mode).
void resetRouter() {
  _router?.dispose();
  _router = null;
  // Static, so it survives between tests and between hot restarts: a
  // leftover pending link would redirect the next boot somewhere nobody
  // asked for.
  _pendingDeepLink = null;
}

/// The observer used for `reportTabSwap` only — **never attached to a
/// Navigator.**
///
/// A Flutter `NavigatorObserver` may attach to exactly one Navigator;
/// `HeroControllerScope` asserts `observer.navigator == null` when it
/// installs one. cla-4 shared a single instance across the root Navigator
/// and every shell branch, which `StatefulShellRoute.indexedStack` gives
/// its own Navigator each — so the second attach threw
/// `observer.navigator == null is not true` and the content pane rendered
/// the red error screen.
///
/// **In release that assertion is stripped**, so production did not throw:
/// the `navigator` field was silently overwritten by the last attach, and
/// route/paint events were attributed to one Navigator instead of six.
/// Debug failed loudly; release failed wrongly and silently, which is why
/// nothing in production QA ever surfaced it.
///
/// Sharing was never needed: the observer holds no cross-Navigator state.
/// Its only mutable field is a debug log latch (now static, so "warn
/// once" still holds across instances), and the state that genuinely is
/// shared — `ClientLatencyIngest` — is resolved per event through a
/// closure. So each Navigator gets its own instance via
/// [_newPerfObserver], and they all write to the same ingest.
PerfNavigatorObserver? _perfObserver;

/// Drop the cached observer. Companion to [resetRouter] for hot-restart
/// and for tests that re-register the GetIt graph between cases.
void resetPerfNavigatorObserver() {
  _perfObserver = null;
}

/// A fresh observer for one Navigator. One per attach site — see
/// [_perfObserver] for why they must not be shared.
PerfNavigatorObserver _newPerfObserver() {
  return PerfNavigatorObserver(
    // e2egetit: resolve through the registration guard, not straight out
    // of GetIt. `main()` skips `_bootstrapClientLatencyIngest()` under
    // `E2E_MODE=true` and runs it `unawaited` otherwise, so the observer
    // outlives at least one window where the singleton doesn't exist.
    // Observers are installed on every Navigator here and fire from a
    // scheduler callback, so a throw takes down the whole first frame.
    ingestResolver: () => GetIt.I.isRegistered<ClientLatencyIngest>()
        ? getIt<ClientLatencyIngest>()
        : null,
    routePathResolver: () => _router?.state.fullPath,
  );
}

/// The unattached instance backing [perfNavigatorObserver].
PerfNavigatorObserver _resolvePerfObserver() =>
    _perfObserver ??= _newPerfObserver();

/// Exposed for `ScaffoldWithBottomNav` (cla-4): bottom-tab swaps don't
/// fire `didPush` on any Navigator, so the shell calls this when the
/// branch index changes.
///
/// Always non-null: the observer itself is tolerant of a missing ingest
/// (see [_resolvePerfObserver]). Gating this getter on `isRegistered`
/// used to lose every tab swap that happened before the ingest bootstrap
/// resolved, because the shell caches nothing and simply saw null.
PerfNavigatorObserver? get perfNavigatorObserver => _resolvePerfObserver();

/// Where an unauthenticated deep link wanted to go, held across the login
/// round trip.
///
/// Without this, sending someone to `/login` **loses** the route they
/// asked for: the "already onboarded" rule below then forwards them to
/// `/`. Deep-linking while signed out would take you to Home, which is
/// the same user-visible failure as the one this file's `initialLocation`
/// used to cause, just on a different path.
String? _pendingDeepLink;

@visibleForTesting
String? get pendingDeepLink => _pendingDeepLink;

/// Decide the redirect, if any, for one navigation.
///
/// Pulled out of the `GoRouter` closure deliberately: as a closure, none
/// of these branches could be unit-tested without building a router and a
/// widget tree, and the deep-link case below shipped broken precisely
/// because nothing could assert on it cheaply.
@visibleForTesting
String? resolveAuthRedirect({
  required String location,
  required String fullUri,
  required bool isAuthenticated,
  required bool hasCompletedOnboarding,
  required bool isAdmin,
  // aicns2: `ai_consent.needs_prompt` from `/v1/users/me`. Optional so the
  // pre-consent call sites and tests read unchanged.
  bool aiConsentNeedsPrompt = false,
}) {
  final isOnLoginPage = location == '/login';
  final isOnOnboardingPage = location.startsWith('/onboarding');
  // Public share landing pages (recipe + meal) are reachable without
  // auth. A stranger tapping a `https://palateful.app/meal-public/…`
  // link must hit the screen directly, not bounce to /login.
  //
  // NOTE: this is an allowlist of routes permitted to keep their own URL,
  // and it is the *auth* half of that. The other half — routes keeping
  // their URL at all — used to be decided by `initialLocation: '/login'`
  // discarding every URL on a cold load, so only these two ever worked.
  // Which routes are public is a product/security decision and is
  // deliberately not changed here.
  final isOnPublicSharePage = location.startsWith('/recipe-public/') ||
      location.startsWith('/meal-public/');

  if (!isAuthenticated && !isOnLoginPage && !isOnPublicSharePage) {
    // Remember where they were going, so login returns them there.
    _pendingDeepLink = fullUri;
    return '/login';
  }

  if (isAuthenticated && !hasCompletedOnboarding && !isOnOnboardingPage &&
      !isOnPublicSharePage) {
    return '/onboarding/welcome';
  }

  if (isAuthenticated && hasCompletedOnboarding &&
      (isOnLoginPage || isOnOnboardingPage)) {
    final pending = _pendingDeepLink;
    _pendingDeepLink = null;
    // Only honour a pending link that isn't itself the login/onboarding
    // page, or this returns to where it started and loops.
    if (pending != null &&
        pending != '/login' &&
        !pending.startsWith('/onboarding')) {
      return pending;
    }
    return '/';
  }

  if (location.startsWith('/admin') && !isAdmin) {
    return '/';
  }

  // aicns2: an onboarded user the server has not asked yet (or who granted
  // an older disclosure) sees the one AI-consent screen at launch. The
  // server's `needs_prompt` is the whole "have we asked?" state: it flips
  // false on ANY answer, so this cannot fire again after Allow or Not now,
  // and the device keeps no flag of its own. New users get the same screen
  // as an onboarding step instead (`/onboarding/ai-consent`), which the
  // `!hasCompletedOnboarding` rule above routes to first. Where they were
  // going rides along in `return`, so answering lands them there, not on
  // Home — the same loss the pending-deep-link code above guards against.
  if (isAuthenticated &&
      hasCompletedOnboarding &&
      aiConsentNeedsPrompt &&
      location != '/ai-consent' &&
      !isOnPublicSharePage) {
    return aiConsentLaunchPath(returnTo: fullUri);
  }

  return null;
}

/// `/ai-consent`, carrying [returnTo] (a full in-app URI) when it is
/// somewhere other than Home. Shared with the tests so the encoding is
/// asserted in one place.
@visibleForTesting
String aiConsentLaunchPath({String? returnTo}) {
  if (returnTo == null || returnTo.isEmpty || returnTo == '/') {
    return '/ai-consent';
  }
  return '/ai-consent?return=${Uri.encodeQueryComponent(returnTo)}';
}

GoRouter get appRouter {
  _router ??= GoRouter(
    navigatorKey: _rootNavigatorKey,
    // NO `initialLocation`. Setting it to '/login' meant the router
    // started there rather than adopting the URL the app was opened with,
    // so on web **every deep link and every refresh was discarded** and
    // the "already onboarded" rule forwarded the user to `/`. `/` was not
    // a fallback, it was the only reachable entry point on a cold load:
    // refresh anywhere but Home returned you Home, bookmarks did not
    // work, and shared in-app links did not work.
    //
    // Omitting it makes go_router use the platform's initial route —
    // the browser URL on web, the launching deep link (or `/`) on
    // mobile — which is the correct behaviour on both. Nothing else here
    // depended on starting at '/login': the `redirect` below sends an
    // unauthenticated user there from wherever they land.
    observers: [CrashlyticsNavObserver(), _newPerfObserver()],
    refreshListenable: getIt<AuthService>(),
    redirect: (context, state) {
      final authService = getIt<AuthService>();
      final target = resolveAuthRedirect(
        location: state.matchedLocation,
        fullUri: state.uri.toString(),
        isAuthenticated: authService.isAuthenticated,
        hasCompletedOnboarding: authService.hasCompletedOnboarding,
        isAdmin: authService.isAdmin,
        aiConsentNeedsPrompt: authService.aiConsentNeedsPrompt,
      );
      debugPrint('Router redirect: location=${state.matchedLocation}, '
          'isAuthenticated=${authService.isAuthenticated}, '
          'hasCompletedOnboarding=${authService.hasCompletedOnboarding} '
          '→ ${target ?? "no redirect"}');
      return target;
    },
    routes: [
      // Non-shell routes (outside bottom nav)
      GoRoute(
        path: '/login',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: '/onboarding/welcome',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const OnboardingWelcomeScreen(),
      ),
      GoRoute(
        path: '/onboarding/notifications',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) {
          final extra = state.extra as Map<String, dynamic>?;
          final name = extra?['name'] as String? ?? '';
          return OnboardingNotificationPermissionScreen(name: name);
        },
      ),
      // aicns2: the one AI-consent screen, as an onboarding step. Reached
      // from the notifications step; continues to `/onboarding/start`.
      GoRoute(
        path: '/onboarding/ai-consent',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => aiConsentScreenFromRouteState(
          state,
          mode: AiConsentScreenMode.onboarding,
        ),
      ),
      // aicns2: the same screen for an already-onboarded user — once at
      // launch via `resolveAuthRedirect` (`?return=` carries where they
      // were going), or from the Settings toggle (`?from=settings`).
      GoRoute(
        path: '/ai-consent',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => aiConsentScreenFromRouteState(state),
      ),
      GoRoute(
        path: '/onboarding/start',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) {
          final extra = state.extra as Map<String, dynamic>?;
          final name = extra?['name'] as String? ?? '';
          final notificationPermissionStatus =
              extra?['notification_permission_status'] as String?;
          return OnboardingStartScreen(
            name: name,
            notificationPermissionStatus: notificationPermissionStatus,
          );
        },
      ),
      // Archived recipes (must be before /recipes/:id to avoid path collision)
      GoRoute(
        path: '/recipes/archived',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const ArchivedRecipesScreen(),
      ),
      // Favorites — destination for the System "Favorites" tile on
      // RecipeBooksScreen (recipe-defaults-3).
      GoRoute(
        path: '/favorites',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const FavoritesScreen(),
      ),
      // Version history (must be before /recipes/:id to avoid path collision)
      GoRoute(
        path: '/recipes/:id/versions',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) {
          final id = state.pathParameters['id']!;
          final extra = state.extra as Map<String, dynamic>?;
          final recipeName = extra?['recipeName'] as String? ?? '';
          return RecipeVersionHistoryScreen(recipeId: id, recipeName: recipeName);
        },
      ),
      GoRoute(
        path: '/recipes/:id/versions/:versionId',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) {
          final id = state.pathParameters['id']!;
          final versionId = state.pathParameters['versionId']!;
          final extra = state.extra as Map<String, dynamic>?;
          final versionNumber = extra?['versionNumber'] as int? ?? 0;
          return RecipeVersionDiffScreen(
            recipeId: id,
            versionId: versionId,
            versionNumber: versionNumber,
          );
        },
      ),
      // Recipe detail and cook mode are outside shell (full-screen)
      GoRoute(
        path: '/recipes/:id',
        parentNavigatorKey: _rootNavigatorKey,
        pageBuilder: (context, state) {
          final id = state.pathParameters['id']!;
          return buildReduceMotionPage(
            context: context,
            state: state,
            child: RecipeDetailScreen(recipeId: id),
          );
        },
      ),
      GoRoute(
        path: '/recipes/:id/edit',
        parentNavigatorKey: _rootNavigatorKey,
        pageBuilder: (context, state) {
          final id = state.pathParameters['id']!;
          return buildReduceMotionPage(
            context: context,
            state: state,
            child: EditRecipeScreen(recipeId: id),
          );
        },
      ),
      // Meals (mcv-4 wires these; mcv-6 fills in the screens).
      GoRoute(
        path: '/meals/:mealId',
        parentNavigatorKey: _rootNavigatorKey,
        pageBuilder: (context, state) {
          final id = state.pathParameters['mealId']!;
          return buildReduceMotionPage(
            context: context,
            state: state,
            child: MealDetailScreen(mealId: id),
          );
        },
      ),
      GoRoute(
        path: '/meals/:mealId/edit',
        parentNavigatorKey: _rootNavigatorKey,
        pageBuilder: (context, state) {
          final id = state.pathParameters['mealId']!;
          return buildReduceMotionPage(
            context: context,
            state: state,
            child: MealEditScreen(mealId: id),
          );
        },
      ),
      GoRoute(
        path: '/recipes/:id/cook',
        parentNavigatorKey: _rootNavigatorKey,
        pageBuilder: (context, state) {
          final id = state.pathParameters['id']!;
          final extra = state.extra as Map<String, dynamic>?;
          final scaleFactor = (extra?['scaleFactor'] as num?)?.toDouble() ?? 1.0;
          return buildReduceMotionPage(
            context: context,
            state: state,
            child: CookModeScreen(recipeId: id, scaleFactor: scaleFactor),
          );
        },
      ),
      GoRoute(
        path: '/meals/:mealId/cook',
        parentNavigatorKey: _rootNavigatorKey,
        pageBuilder: (context, state) {
          final id = state.pathParameters['mealId']!;
          return buildReduceMotionPage(
            context: context,
            state: state,
            child: MealCookModeScreen(mealId: id),
          );
        },
      ),
      GoRoute(
        path: '/recipes/add/wizard',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) {
          final extra = state.extra as Map<String, dynamic>?;
          final recipeBookId = extra?['recipeBookId'] as String?;
          return RecipeWizardScreen(recipeBookId: recipeBookId);
        },
      ),
      GoRoute(
        path: '/recipes/add/photo',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) {
          final extra = state.extra as Map<String, dynamic>?;
          final recipeBookId = extra?['recipeBookId'] as String?;
          // sru-3: prefer `extra['initialPath']` (share-intent sandbox
          // paths must not leak into query strings). Query fallback kept
          // so old deep links keep working.
          final initialPath = extra?['initialPath'] as String? ??
              state.uri.queryParameters['path'];
          return PhotoCaptureScreen(
            recipeBookId: recipeBookId,
            initialPath: initialPath,
          );
        },
      ),
      GoRoute(
        path: '/recipes/add/files',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const FileImportScreen(),
      ),
      GoRoute(
        path: '/recipes/add/bulk-urls',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) {
          final extra = state.extra as Map<String, dynamic>?;
          final recipeBookId = extra?['recipeBookId'] as String?;
          return BulkUrlImportScreen(recipeBookId: recipeBookId);
        },
      ),
      GoRoute(
        path: '/recipes/add/url',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) {
          final extra = state.extra as Map<String, dynamic>?;
          final recipeBookId = extra?['recipeBookId'] as String?;
          return UrlImportScreen(recipeBookId: recipeBookId);
        },
      ),

      GoRoute(
        path: '/recipes/add/text',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) {
          final extra = state.extra as Map<String, dynamic>?;
          final recipeBookId = extra?['recipeBookId'] as String?;
          // sru-3: `extra['initialText']` preferred (doesn't leak across OS
          // processes); query-string fallback lets the share flow pass
          // text pulled from a shared .txt file.
          final initialText =
              extra?['initialText'] as String? ??
                  state.uri.queryParameters['text'];
          return TextPasteImportScreen(
            recipeBookId: recipeBookId,
            initialText: initialText,
          );
        },
      ),
      GoRoute(
        path: '/recipes/add/audio',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) {
          final extra = state.extra as Map<String, dynamic>?;
          final recipeBookId = extra?['recipeBookId'] as String?;
          final initialPath = extra?['initialPath'] as String? ??
              state.uri.queryParameters['path'];
          return AudioImportScreen(
            recipeBookId: recipeBookId,
            initialPath: initialPath,
          );
        },
      ),
      GoRoute(
        path: '/recipes/add/pdf',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) {
          final extra = state.extra as Map<String, dynamic>?;
          final recipeBookId = extra?['recipeBookId'] as String?;
          final initialPath = extra?['initialPath'] as String? ??
              state.uri.queryParameters['path'];
          return PdfImportScreen(
            recipeBookId: recipeBookId,
            initialPath: initialPath,
          );
        },
      ),
      GoRoute(
        path: '/recipes/add/spreadsheet',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) {
          final extra = state.extra as Map<String, dynamic>?;
          final recipeBookId = extra?['recipeBookId'] as String?;
          final initialPath = extra?['initialPath'] as String? ??
              state.uri.queryParameters['path'];
          return SpreadsheetImportScreen(
            recipeBookId: recipeBookId,
            initialPath: initialPath,
          );
        },
      ),
      // sru-5: stand-alone video file import. Receive flow routes
      // `video/*` shares directly through sru-4's upload sequence;
      // this screen is for the Add Recipe sheet's "Video File" entry.
      GoRoute(
        path: '/recipes/add/video',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) {
          final extra = state.extra as Map<String, dynamic>?;
          final recipeBookId = extra?['recipeBookId'] as String?;
          final initialPath = extra?['initialPath'] as String? ??
              state.uri.queryParameters['path'];
          return VideoFileImportScreen(
            recipeBookId: recipeBookId,
            initialPath: initialPath,
          );
        },
      ),
      GoRoute(
        path: '/recipes/add/share',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) {
          final url = state.uri.queryParameters['url'] ?? '';
          return ShareImportScreen(initialUrl: url);
        },
      ),
      // sru-1: universal receive landing. Accepts a shared URL, file
      // path, or explicit `unsupported=true`; threads to the typed
      // import flow or the Activity Hub.
      GoRoute(
        path: '/recipes/add/receive',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) {
          final qp = state.uri.queryParameters;
          return ReceiveImportScreen(
            url: qp['url'],
            path: qp['path'],
            mime: qp['mime'],
            unsupported: qp['unsupported'] == 'true',
            filename: qp['filename'],
            bookId: qp['book_id'],
          );
        },
      ),
      GoRoute(
        path: '/recipes/import/review-list/:jobId',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) {
          final jobId = state.pathParameters['jobId']!;
          return ImportReviewListScreen(jobId: jobId);
        },
      ),
      GoRoute(
        path: '/recipes/import/review/:itemId',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) {
          final itemId = state.pathParameters['itemId']!;
          return ImportItemReviewScreen(itemId: itemId);
        },
      ),

      GoRoute(
        path: '/invitations',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const InvitationsScreen(),
      ),
      GoRoute(
        path: '/profile/recurring-plans',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const RecurringPlansScreen(),
      ),
      GoRoute(
        path: '/profile/shared-calendars',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const SharedCalendarsScreen(),
      ),
      GoRoute(
        path: '/profile/blocked-users',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const BlockedUsersScreen(),
      ),
      GoRoute(
        path: '/invite/:token',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) {
          final token = state.pathParameters['token']!;
          return InviteLinkPreviewScreen(token: token);
        },
      ),
      GoRoute(
        path: '/recipe-public/:token',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) {
          final token = state.pathParameters['token']!;
          return PublicRecipeScreen(token: token);
        },
      ),
      GoRoute(
        path: '/meal-public/:token',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) {
          final token = state.pathParameters['token']!;
          return PublicMealScreen(token: token);
        },
      ),
      GoRoute(
        path: '/chat/:threadId',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) {
          final threadId = state.pathParameters['threadId']!;
          return ChatScreen(threadId: threadId);
        },
      ),

      // Admin routes (outside shell — web-only admin dashboard)
      GoRoute(
        path: '/admin',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const AdminDashboardScreen(),
      ),
      GoRoute(
        path: '/admin/logs',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const AdminLogsScreen(),
      ),
      GoRoute(
        path: '/admin/errors',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const AdminErrorsScreen(),
      ),
      GoRoute(
        path: '/admin/errors/:id',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) {
          final id = state.pathParameters['id']!;
          return AdminErrorDetailScreen(errorId: id);
        },
      ),
      GoRoute(
        path: '/admin/users',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const AdminUsersScreen(),
      ),
      GoRoute(
        path: '/admin/feedback',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) {
          final status = state.uri.queryParameters['status'];
          return AdminFeedbackScreen(initialStatus: status);
        },
      ),
      GoRoute(
        path: '/admin/metrics',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const AdminMetricsScreen(),
      ),
      // admin-request-intake FR-14. Top-level like its siblings, so a push
      // from anywhere (the dashboard tile, or a later trigger) lands on the
      // form alone, and the `/admin` prefix keeps it behind the admin
      // redirect in resolveAuthRedirect.
      GoRoute(
        path: AdminDevRequestNewScreen.routePath,
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const AdminDevRequestNewScreen(),
      ),

      // Recipe books routes (outside shell — navigated via push)
      GoRoute(
        path: '/recipe-books',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const RecipeBooksScreen(),
      ),
      GoRoute(
        path: '/recipe-books/archived',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const ArchivedRecipeBooksScreen(),
      ),
      GoRoute(
        path: '/recipe-books/:id',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) {
          final id = state.pathParameters['id']!;
          return RecipeBookDetailScreen(recipeBookId: id);
        },
      ),
      GoRoute(
        path: '/recipe-books/:id/members',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) {
          final id = state.pathParameters['id']!;
          final role = state.uri.queryParameters['role'] ?? 'viewer';
          return RecipeBookMembersScreen(
            recipeBookId: id,
            userRole: role,
          );
        },
      ),
      GoRoute(
        path: '/calendar/:id/members',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) {
          final id = state.pathParameters['id']!;
          final role = state.uri.queryParameters['role'] ?? 'editor';
          final name = state.uri.queryParameters['name'] ?? 'Calendar';
          return CalendarMembersScreen(
            calendarId: id,
            calendarName: name,
            userRole: role,
          );
        },
      ),

      // Shell route with bottom navigation
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return ScaffoldWithBottomNav(navigationShell: navigationShell);
        },
        branches: [
          // Home tab (index 0)
          StatefulShellBranch(
            navigatorKey: _homeNavigatorKey,
            observers: [_newPerfObserver()],
            routes: [
              GoRoute(
                path: '/',
                builder: (context, state) => const HomeScreen(),
              ),
              GoRoute(
                path: '/search',
                builder: (context, state) => SearchScreen(
                  initialQuery: state.uri.queryParameters['q'],
                ),
              ),
              GoRoute(
                path: '/pantry',
                builder: (context, state) => const PantryListScreen(),
                routes: [
                  GoRoute(
                    path: 'add',
                    builder: (context, state) =>
                        const PantryEditorScreen(ingredientId: 'new'),
                  ),
                  GoRoute(
                    path: 'edit/:ingredientId',
                    builder: (context, state) => PantryEditorScreen(
                      ingredientId: state.pathParameters['ingredientId']!,
                    ),
                  ),
                ],
              ),
            ],
          ),
          // Cart tab (index 1)
          StatefulShellBranch(
            navigatorKey: _cartNavigatorKey,
            observers: [_newPerfObserver()],
            routes: [
              GoRoute(
                path: '/cart',
                builder: (context, state) => const CartScreen(),
              ),
              GoRoute(
                path: '/shopping-lists/:id',
                builder: (context, state) {
                  final id = state.pathParameters['id']!;
                  return ShoppingListScreen(listId: id);
                },
              ),
            ],
          ),
          // Activity tab (index 2)
          StatefulShellBranch(
            navigatorKey: _activityNavigatorKey,
            observers: [_newPerfObserver()],
            routes: [
              GoRoute(
                path: '/activity',
                // ahr-2: canonical deep-link `/activity?tab=<notifications|imports>`.
                // Legacy `/activity?filter=imports` is mapped forward for
                // one release; any other `?filter=*` is ignored. When both
                // `tab` and `filter` are present, `tab` wins.
                redirect: (context, state) {
                  final qp = state.uri.queryParameters;
                  if (qp['tab'] != null) return null;
                  final filter = qp['filter'];
                  if (filter == null) return null;
                  final mapped = filter == 'imports' ? 'imports' : 'notifications';
                  return '/activity?tab=$mapped';
                },
                builder: (context, state) {
                  final tab = state.uri.queryParameters['tab'];
                  return ActivityScreen(initialTab: tab);
                },
                routes: [
                  // ahr-7: the legacy `/activity/import-history` path is
                  // gone — any navigation to it is redirected to
                  // `/activity?tab=imports`. Kept as a router redirect
                  // (not a builder) so stale push payloads and in-app
                  // navigations both resolve to the shell.
                  GoRoute(
                    path: 'import-history',
                    redirect: (context, state) => ActivityRoutes.hubPath,
                  ),
                ],
              ),
            ],
          ),
          // Calendar tab (index 3)
          StatefulShellBranch(
            navigatorKey: _calendarNavigatorKey,
            observers: [_newPerfObserver()],
            routes: [
              GoRoute(
                path: '/calendar',
                builder: (context, state) => const CalendarScreen(),
                routes: [
                  // nfn-5 — meal_event detail target for push deep-links.
                  // Keeps the calendar nav shell so the bottom nav persists.
                  GoRoute(
                    path: 'meals/:id',
                    builder: (context, state) =>
                        calendar_detail.MealEventDetailScreen(
                      mealEventId: state.pathParameters['id']!,
                    ),
                  ),
                ],
              ),
            ],
          ),
          // Profile tab (index 4)
          StatefulShellBranch(
            navigatorKey: _profileNavigatorKey,
            observers: [_newPerfObserver()],
            routes: [
              GoRoute(
                path: '/profile',
                builder: (context, state) => const ProfileScreen(),
                routes: [
                  GoRoute(
                    path: 'notifications',
                    builder: (context, state) =>
                        const NotificationPreferencesScreen(),
                  ),
                  GoRoute(
                    path: 'why-we-are-free',
                    builder: (context, state) => const WhyWeAreFreePage(),
                  ),
                  GoRoute(
                    path: 'delete-account',
                    builder: (context, state) => const DeleteAccountScreen(),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    ],
  );
  return _router!;
}
