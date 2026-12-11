import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/ai_consent/ai_consent.dart';
import '../../core/di/injection.dart';
import '../../core/services/api_client.dart';
import 'chat_service.dart';

// ---------------------------------------------------------------------------
// Service provider
// ---------------------------------------------------------------------------

final chatServiceProvider = Provider<ChatService>((ref) {
  final apiClient = getIt<ApiClient>();
  return ChatService(apiClient.dio);
});

// ---------------------------------------------------------------------------
// Thread list
// ---------------------------------------------------------------------------

class ThreadListNotifier extends AsyncNotifier<List<ChatThread>> {
  @override
  Future<List<ChatThread>> build() => _fetch();

  Future<List<ChatThread>> _fetch() {
    return ref.read(chatServiceProvider).listThreads();
  }

  Future<ChatThread> createThread({String? title}) async {
    final thread =
        await ref.read(chatServiceProvider).createThread(title: title);
    state = AsyncData([thread, ...state.value ?? []]);
    return thread;
  }

  Future<void> deleteThread(String threadId) async {
    await ref.read(chatServiceProvider).deleteThread(threadId);
    state = AsyncData(
      (state.value ?? []).where((t) => t.id != threadId).toList(),
    );
  }

  Future<void> refresh() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(_fetch);
  }
}

final threadListProvider =
    AsyncNotifierProvider<ThreadListNotifier, List<ChatThread>>(
  ThreadListNotifier.new,
);

// ---------------------------------------------------------------------------
// Chat message model used by the active chat
// ---------------------------------------------------------------------------

class ActiveChatMessage {
  final String id;
  final String role;
  final String content;
  final bool isStreaming;
  final bool isToolActivity;
  final List<RecipeResult>? recipeResults;

  /// aicns2: the server refused this turn for want of AI consent. The
  /// bubble renders the explanation with a path to Settings instead of an
  /// error string.
  final bool aiConsentRequired;

  const ActiveChatMessage({
    required this.id,
    required this.role,
    required this.content,
    this.isStreaming = false,
    this.isToolActivity = false,
    this.recipeResults,
    this.aiConsentRequired = false,
  });

  ActiveChatMessage copyWith({
    String? content,
    bool? isStreaming,
    bool? isToolActivity,
    List<RecipeResult>? recipeResults,
    bool? aiConsentRequired,
  }) =>
      ActiveChatMessage(
        id: id,
        role: role,
        content: content ?? this.content,
        isStreaming: isStreaming ?? this.isStreaming,
        isToolActivity: isToolActivity ?? this.isToolActivity,
        recipeResults: recipeResults ?? this.recipeResults,
        aiConsentRequired: aiConsentRequired ?? this.aiConsentRequired,
      );
}

// ---------------------------------------------------------------------------
// Active chat notifier
// ---------------------------------------------------------------------------

class ActiveChatNotifier
    extends AsyncNotifier<(String, List<ActiveChatMessage>)> {
  String? _threadId;

  @override
  Future<(String, List<ActiveChatMessage>)> build() async {
    // Start empty — caller sets thread via loadThread()
    return ('', <ActiveChatMessage>[]);
  }

  Future<void> loadThread(String threadId) async {
    _threadId = threadId;
    state = const AsyncLoading();
    final (thread, rawMessages) =
        await ref.read(chatServiceProvider).getThread(threadId);
    final messages = rawMessages
        .map((m) => ActiveChatMessage(
              id: m.id,
              role: m.role,
              content: m.content ?? '',
            ))
        .toList();
    state = AsyncData((thread.id, messages));
  }

  Future<void> sendMessage(String text) async {
    if (_threadId == null) return;
    final current = state.value;
    if (current == null) return;

    final (threadId, messages) = current;

    // Optimistically add user message
    final userMsg = ActiveChatMessage(
      id: 'temp-user-${DateTime.now().millisecondsSinceEpoch}',
      role: 'user',
      content: text,
    );
    // Add streaming placeholder for assistant
    final assistantMsg = ActiveChatMessage(
      id: 'temp-ai-${DateTime.now().millisecondsSinceEpoch}',
      role: 'assistant',
      content: '',
      isStreaming: true,
    );
    state = AsyncData((threadId, [...messages, userMsg, assistantMsg]));

    try {
      await for (final event in ref
          .read(chatServiceProvider)
          .sendMessage(_threadId!, text)) {
        final cur = state.value;
        if (cur == null) break;
        final (tid, msgs) = cur;

        switch (event) {
          case TokenEvent(:final content):
            // Update only the streaming message — avoid mapping entire list
            final idx = msgs.indexWhere((m) => m.id == assistantMsg.id);
            if (idx != -1) {
              final updated = List<ActiveChatMessage>.of(msgs);
              updated[idx] = msgs[idx].copyWith(
                content: msgs[idx].content + content,
                isToolActivity: false,
              );
              state = AsyncData((tid, updated));
            }

          case ToolCallEvent(:final name):
            final label = switch (name) {
              'search_recipes' => 'Searching recipes…',
              'add_note_to_recipe' => 'Adding note…',
              'suggest_recipe' => 'Creating recipe…',
              _ => 'Working…',
            };
            final updated = msgs.map((m) {
              if (m.id == assistantMsg.id) {
                return m.copyWith(
                  content: label,
                  isToolActivity: true,
                );
              }
              return m;
            }).toList();
            state = AsyncData((tid, updated));

          case ToolResultEvent(:final recipes):
            final updated = msgs.map((m) {
              if (m.id == assistantMsg.id) {
                return m.copyWith(
                  content: '',  // clear tool activity label so it doesn't bleed into LLM response
                  isToolActivity: false,
                  recipeResults: (recipes != null && recipes.isNotEmpty) ? recipes : null,
                );
              }
              return m;
            }).toList();
            state = AsyncData((tid, updated));

          case DoneEvent(:final messageId):
            final updated = msgs.map((m) {
              if (m.id == assistantMsg.id) {
                return ActiveChatMessage(
                  id: messageId,
                  role: 'assistant',
                  content: m.content,
                  isStreaming: false,
                  recipeResults: m.recipeResults,  // preserve recipe cards after streaming
                );
              }
              return m;
            }).toList();
            state = AsyncData((tid, updated));

          case ErrorEvent(:final message, :final code):
            final consent = code == kAiConsentRequiredStringCode;
            final updated = msgs.map((m) {
              if (m.id == assistantMsg.id) {
                return m.copyWith(
                  content: consent ? '' : 'Error: $message',
                  isStreaming: false,
                  isToolActivity: false,
                  aiConsentRequired: consent,
                );
              }
              return m;
            }).toList();
            state = AsyncData((tid, updated));
        }
      }
    } catch (e) {
      final cur = state.value;
      if (cur != null) {
        final (tid, msgs) = cur;
        // aicns2: the typed 403 before the stream opens is the declined
        // state, not a failure; the bubble explains and points at Settings.
        final consent = isAiConsentRequired(e);
        final updated = msgs.map((m) {
          if (m.id == assistantMsg.id) {
            return m.copyWith(
              content: consent ? '' : 'Error: $e',
              isStreaming: false,
              isToolActivity: false,
              aiConsentRequired: consent,
            );
          }
          return m;
        }).toList();
        state = AsyncData((tid, updated));
      }
    }
  }
}

final activeChatProvider =
    AsyncNotifierProvider<ActiveChatNotifier, (String, List<ActiveChatMessage>)>(
  ActiveChatNotifier.new,
);
