import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/state/mutation_bus.dart';
import '../services/user_safety_service.dart';

/// The signed-in user's own blocks (`GET /v1/users/me/blocks`), newest
/// first. Refetches on [UserBlocked] and [UserUnblocked], so a block made
/// anywhere in the app shows up here without a pull-to-refresh.
final blockedUsersProvider =
    FutureProvider.autoDispose<List<BlockedUser>>((ref) async {
  final sub = ref.read(mutationBusProvider).listen((event) {
    if (event is UserBlocked || event is UserUnblocked) ref.invalidateSelf();
  });
  ref.onDispose(sub.cancel);

  return UserSafetyService.resolve().listBlockedUsers();
});
