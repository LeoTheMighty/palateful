// The welcome screen's "Cook" card describes what cook mode does: one step at
// a time, timers, and a screen kept awake (cook_mode_screen.dart,
// WakelockPlus). It must not say "hands-free". Steps move by tap or swipe,
// and the app has no voice input: the microphone and speech-recognition
// permissions were removed (#168, Leo 2026-12-17).
//
// This pumps the REAL OnboardingWelcomeScreen with a fake ApiClient, not a
// copy of its widget tree, so a change to the shipped copy fails here.

import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:palateful/core/services/api_client.dart';
import 'package:palateful/core/services/auth_service.dart';
import 'package:palateful/features/onboarding/onboarding_welcome_screen.dart';

class _NewUserApi extends ApiClient {
  @override
  Future<Response> getMe() async => Response(
        data: {'name': 'Sam', 'has_completed_onboarding': false},
        statusCode: 200,
        requestOptions: RequestOptions(path: '/v1/users/me'),
      );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    GetIt.instance.reset();
    GetIt.instance.registerSingleton<ApiClient>(_NewUserApi());
    GetIt.instance.registerSingleton<AuthService>(AuthService());
  });

  tearDown(() => GetIt.instance.reset());

  testWidgets('the Cook card says what cook mode does, not "hands-free"',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: OnboardingWelcomeScreen()),
    );
    await tester.pump(); // getMe resolves; the loading spinner goes away

    expect(find.text('Cook'), findsOneWidget);
    expect(
      find.text('Step-by-step cooking mode with timers that keeps the screen on'),
      findsOneWidget,
    );
    expect(
      find.textContaining(RegExp('hands[- ]?free', caseSensitive: false)),
      findsNothing,
    );
  });
}
