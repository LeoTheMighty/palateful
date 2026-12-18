// ugcrb2 — what UserSafetyService actually puts on the wire, through the
// real ApiClient (the widget tests use a fake client, which cannot see a
// wrong path, method or body key).

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:palateful/core/services/api_client.dart';
import 'package:palateful/features/safety/services/user_safety_service.dart';

class _Sent {
  _Sent(this.method, this.path, this.body, this.extra);
  final String method;
  final String path;
  final Object? body;
  final Map<String, dynamic> extra;
}

class _RecordingAdapter implements HttpClientAdapter {
  final List<_Sent> sent = [];
  Object reply = <String, dynamic>{};

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    Object? json;
    if (requestStream != null) {
      final bytes = await requestStream.expand((c) => c).toList();
      if (bytes.isNotEmpty) json = jsonDecode(utf8.decode(bytes));
    }
    sent.add(_Sent(options.method, options.path, json, options.extra));
    return ResponseBody.fromString(jsonEncode(reply), 200, headers: {
      Headers.contentTypeHeader: ['application/json'],
    });
  }
}

void main() {
  late _RecordingAdapter adapter;
  late UserSafetyService service;

  setUp(() {
    adapter = _RecordingAdapter();
    final client = ApiClient();
    client.dio.httpClientAdapter = adapter;
    service = UserSafetyService(client);
  });

  test('block is POST /v1/users/{id}/block', () async {
    await service.blockUser('u-1');
    expect(adapter.sent.single.method, 'POST');
    expect(adapter.sent.single.path, '/v1/users/u-1/block');
  });

  test('unblock is DELETE /v1/users/{id}/block', () async {
    await service.unblockUser('u-1');
    expect(adapter.sent.single.method, 'DELETE');
    expect(adapter.sent.single.path, '/v1/users/u-1/block');
  });

  test('the block list is GET /v1/users/me/blocks, never deduplicated, '
      'and parses the server shape', () async {
    adapter.reply = {
      'blocks': [
        {
          'user': {'id': 'u-2', 'username': 'bo', 'name': 'Bo', 'picture': null},
          'blocked_at': '2026-12-16T10:00:00Z',
        },
      ],
      'count': 1,
    };
    final users = await service.listBlockedUsers();
    expect(adapter.sent.single.method, 'GET');
    expect(adapter.sent.single.path, '/v1/users/me/blocks');
    expect(adapter.sent.single.extra['no_dedup'], isTrue);
    expect(users.single.id, 'u-2');
    expect(users.single.displayName, '@bo');
    expect(users.single.blockedAt, DateTime.utc(2026, 12, 16, 10));
  });

  test('a report posts the server field names and values', () async {
    await service.report(
      targetType: ReportTargetType.recipe,
      targetId: 'r-1',
      reason: ReportReason.impersonation,
      details: 'copied from my book',
    );
    expect(adapter.sent.single.method, 'POST');
    expect(adapter.sent.single.path, '/v1/reports');
    expect(adapter.sent.single.body, {
      'target_type': 'recipe',
      'target_id': 'r-1',
      'reason': 'impersonation',
      'details': 'copied from my book',
    });
  });

  test('a report without details sends no details key', () async {
    await service.report(
      targetType: ReportTargetType.user,
      targetId: 'u-1',
      reason: ReportReason.spam,
    );
    // The server forbids extra fields and accepts a missing `details`.
    expect(adapter.sent.single.body, {
      'target_type': 'user',
      'target_id': 'u-1',
      'reason': 'spam',
    });
  });
}
