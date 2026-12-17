// ugcrb2 — shared fakes for the Report / Block widget tests.
//
// Not a test file (no `_test.dart` suffix): imported by the per-surface
// tests. The fake records every block / unblock / report call so a test
// can assert what reached the "server", and keeps a server-side block list
// so `GET /v1/users/me/blocks` reflects earlier calls.

import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:palateful/core/services/api_client.dart';
import 'package:palateful/core/services/auth_service.dart';
import 'package:palateful/features/calendar/services/calendar_service.dart';
import 'package:palateful/features/profile/providers/profile_provider.dart';
import 'package:palateful/features/recipe_books/services/recipe_book_service.dart';

Response<dynamic> fakeResponse(dynamic data, {int status = 200}) => Response(
      data: data,
      requestOptions: RequestOptions(path: ''),
      statusCode: status,
    );

DioException httpError(int status) => DioException(
      requestOptions: RequestOptions(path: ''),
      response: Response(
        requestOptions: RequestOptions(path: ''),
        statusCode: status,
      ),
      type: DioExceptionType.badResponse,
    );

Map<String, dynamic> userJson(String id, {String? username, String? name}) => {
      'id': id,
      'username': username,
      'name': name,
      'picture': null,
    };

class SafetyFakeApi extends ApiClient {
  // What reached the server.
  final List<String> blockCalls = [];
  final List<String> unblockCalls = [];
  final List<Map<String, dynamic>> reportCalls = [];
  int listBlocksCalls = 0;
  int receivedInvitationCalls = 0;

  // Failure injection: thrown by the next call (and every one after).
  Object? blockError;
  Object? unblockError;
  Object? reportError;
  Object? listBlocksError;
  Object? invitationsError;

  /// When set, a block waits for it before answering (holds it in flight).
  Future<void>? blockGate;

  /// Server-side state of the caller's blocks (newest first).
  final List<Map<String, dynamic>> serverBlocks = [];

  /// Users the fake knows, so a block can be listed with a name.
  final Map<String, Map<String, dynamic>> knownUsers = {};

  // Per-surface data.
  Map<String, dynamic> searchData = const {
    'my_recipes': [],
    'public_recipes': [],
    'my_meals': [],
    'users': [],
  };
  List<dynamic> receivedInvitations = [];
  List<dynamic> sentInvitations = [];
  Map<String, dynamic>? invitePreview;
  Map<String, dynamic>? recipeBook;
  List<Map<String, dynamic>> calendarMembers = [];

  @override
  Future<Response> blockUser(String userId) async {
    if (blockGate != null) await blockGate;
    if (blockError != null) throw blockError!;
    blockCalls.add(userId);
    final already = serverBlocks.any((b) => b['user']['id'] == userId);
    if (!already) {
      serverBlocks.insert(0, {
        'user': knownUsers[userId] ?? userJson(userId),
        'blocked_at': '2026-12-16T10:00:00Z',
      });
    }
    return fakeResponse(
      {'blocked_user': knownUsers[userId], 'already_blocked': already},
      status: already ? 200 : 201,
    );
  }

  @override
  Future<Response> unblockUser(String userId) async {
    if (unblockError != null) throw unblockError!;
    unblockCalls.add(userId);
    serverBlocks.removeWhere((b) => b['user']['id'] == userId);
    return fakeResponse({'unblocked': true});
  }

  @override
  Future<Response> listBlockedUsers() async {
    listBlocksCalls++;
    if (listBlocksError != null) throw listBlocksError!;
    return fakeResponse({
      'blocks': List.of(serverBlocks),
      'count': serverBlocks.length,
    });
  }

  @override
  Future<Response> createReport({
    required String targetType,
    required String targetId,
    required String reason,
    String? details,
  }) async {
    if (reportError != null) throw reportError!;
    reportCalls.add({
      'target_type': targetType,
      'target_id': targetId,
      'reason': reason,
      'details': details,
    });
    return fakeResponse({'id': 'report-1', 'status': 'unread'}, status: 201);
  }

  @override
  Future<Response> search(
    String query, {
    int limit = 20,
    String? bookId,
    List<String>? tags,
    int? maxPrepTime,
    int? maxCookTime,
    String? scope,
  }) async =>
      fakeResponse({'query': query, ...searchData});

  @override
  Future<Response> listReceivedInvitations() async {
    receivedInvitationCalls++;
    if (invitationsError != null) throw invitationsError!;
    return fakeResponse(List.of(receivedInvitations));
  }

  @override
  Future<Response> listSentInvitations() async =>
      fakeResponse(List.of(sentInvitations));

  @override
  Future<Response> previewInviteLink(String token) async =>
      fakeResponse(invitePreview);

  @override
  Future<Response> getRecipeBook(String id) async => fakeResponse(recipeBook);

  @override
  Future<Response> listCalendarMembers(String calendarId) async =>
      fakeResponse({'members': calendarMembers});
}

void registerSafetyFakes(SafetyFakeApi api) {
  unregisterSafetyFakes();
  final gi = GetIt.instance;
  gi.registerSingleton<ApiClient>(api);
  gi.registerSingleton<AuthService>(AuthService());
  gi.registerSingleton<RecipeBookService>(RecipeBookService(api));
  gi.registerSingleton<CalendarService>(CalendarService(api));
}

void unregisterSafetyFakes() {
  final gi = GetIt.instance;
  if (gi.isRegistered<ApiClient>()) gi.unregister<ApiClient>();
  if (gi.isRegistered<AuthService>()) gi.unregister<AuthService>();
  if (gi.isRegistered<RecipeBookService>()) gi.unregister<RecipeBookService>();
  if (gi.isRegistered<CalendarService>()) gi.unregister<CalendarService>();
}

/// The signed-in user is [meId] (what `UserSafetyMenu` hides itself for).
Widget safetyScope(Widget child, {String meId = 'me'}) => ProviderScope(
      overrides: [
        profileProvider.overrideWith((ref) async => {'id': meId}),
      ],
      child: child,
    );

Widget safetyApp(Widget home, {String meId = 'me'}) =>
    safetyScope(MaterialApp(home: home), meId: meId);

/// A tall surface so list rows and their menus are on screen.
void useTallView(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

/// The narrowest iPhone the app supports (iPhone SE: 320pt).
void useNarrowView(WidgetTester tester) {
  tester.view.physicalSize = const Size(320, 640);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

/// Opens the Report / Block menu for [userId] and taps [item].
Future<void> chooseFromUserMenu(
  WidgetTester tester,
  String userId,
  String item,
) async {
  await tester.tap(find.byKey(Key('user_safety_menu_$userId')));
  await tester.pumpAndSettle();
  await tester.tap(find.text(item).last);
  await tester.pumpAndSettle();
}

Future<void> confirmBlock(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('confirm_block_button')));
  await tester.pumpAndSettle();
}
