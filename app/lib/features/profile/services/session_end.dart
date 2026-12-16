import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/injection.dart';
import '../../../core/services/api_client.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/push_notification_service.dart';
import '../../activity/providers/activity_tab_provider.dart';

/// Ends the signed-in session on this device — the one sequence shared by
/// Logout and Delete account, so the two cannot drift apart.
///
/// [unregisterPushToken] is true for Logout: the FCM token must be removed
/// while the auth token still works. Delete account passes false — the
/// server deleted the account and its tokens, and the call would 401.
Future<void> endSession(WidgetRef ref, {required bool unregisterPushToken}) async {
  // Read before any await: the screen calling this may be disposed by the
  // router's redirect to /login while the awaits below are in flight.
  final activityTab = ref.read(activityTabProvider.notifier);
  if (unregisterPushToken) {
    await getIt<PushNotificationService>().unregisterToken();
  }
  await getIt<AuthService>().logout();
  getIt<ApiClient>().clearAuthToken();
  // The Activity tab choice — and its latch — live in an app-scoped
  // provider that outlives the session, so without this the next user to
  // sign in on this device inherits the previous one's choice AND a latch
  // that suppresses the count-based pick for someone who never chose
  // anything (acttab1).
  activityTab.reset();
}
