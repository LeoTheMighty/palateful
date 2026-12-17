import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import '../../../core/ai_consent/ai_consent.dart';
import '../../../core/di/injection.dart';
import '../../../core/services/api_client.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/error_reporter.dart';
import '../../../shared/widgets/error_banner.dart';
import '../../ai_consent/ai_consent_gate.dart';
import '../../recipe_books/providers/recipe_books_provider.dart';

class ShareImportScreen extends StatefulWidget {
  final String initialUrl;

  const ShareImportScreen({super.key, required this.initialUrl});

  @override
  State<ShareImportScreen> createState() => _ShareImportScreenState();
}

class _ShareImportScreenState extends State<ShareImportScreen> {
  final _apiClient = getIt<ApiClient>();
  final _authService = getIt<AuthService>();

  // Import state
  bool _isImporting = true;
  String? _importJobId;
  String? _importStatus;
  Timer? _pollTimer;
  int _pollCount = 0;
  static const _maxPolls = 120; // 10 minutes at 5s intervals (GPU cold start can take 5+ min)

  // Result state
  Map<String, dynamic>? _importItem;
  Map<String, dynamic>? _parsedRecipe;
  bool _isApproving = false;
  String? _error;
  String? _errorDetail;
  String? _selectedBookId;
  String? _selectedBookName;

  @override
  void initState() {
    super.initState();
    _loadBooksAndStartImport();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadBooksAndStartImport() async {
    try {
      final books = await readRecipeBooks(context);
      if (!mounted) return;

      if (books.isEmpty) {
        setState(() {
          _isImporting = false;
          _error = 'No recipe books available. Create one first.';
        });
        return;
      }

      final defaultId = _authService.defaultRecipeBookId;
      Map<String, dynamic> targetBook;

      // recipe-defaults-4: prefer the system Trying Out book over the
      // legacy `books.first` arbitrary fallback when the user has no
      // default. Story 2's auth-callback hook will eventually set
      // `default_recipe_book_id` server-side, but until that propagates
      // to the client cache (e.g. via a fresh `/v1/users/me` fetch),
      // the system book is the right destination — every existing user
      // got one back-filled by the story-1 migration, and every new
      // user gets one from the story-2 hook.
      Map<String, dynamic>? systemBook;
      for (final b in books) {
        if (b['is_system'] == true) {
          systemBook = b;
          break;
        }
      }

      if (defaultId != null) {
        targetBook = books.firstWhere(
          (b) => b['id']?.toString() == defaultId,
          orElse: () => systemBook ?? books.first,
        );
      } else {
        targetBook = systemBook ?? books.first;
      }

      _selectedBookId = targetBook['id']?.toString();
      _selectedBookName = targetBook['name'] as String?;

      await _startImport();
    } catch (e) {
      if (mounted) {
        setState(() {
          _isImporting = false;
          _error = 'Could not load recipe books.';
          _errorDetail = ErrorReporter.detail(e);
        });
      }
    }
  }

  /// aicns2: the import was refused (or the item failed) for want of AI
  /// consent. The error view then shows the explanation + Settings and no
  /// Retry, which would fail the same way.
  bool _aiConsentRefused = false;

  Future<void> _startImport() async {
    if (_selectedBookId == null) return;

    setState(() {
      _isImporting = true;
      _error = null;
      _aiConsentRefused = false;
    });

    try {
      final response = await _apiClient.startImport(
        _selectedBookId!,
        sourceType: 'url',
        url: widget.initialUrl,
      );
      if (mounted) {
        _importJobId = response.data['id']?.toString();
        _importStatus = response.data['status']?.toString();
        _startPolling();
      }
    } catch (e) {
      if (mounted) {
        if (isAiConsentRequired(e)) {
          setState(() {
            _isImporting = false;
            _aiConsentRefused = true;
            _error = aiFeaturesOffMessage('Importing from a video link');
          });
          return;
        }
        setState(() {
          _isImporting = false;
          _error = 'Could not start import. Please try again.';
          _errorDetail = ErrorReporter.detail(e);
        });
      }
    }
  }

  /// The job failed: read the first item's `error_code` so a consent
  /// refusal renders as the declined state rather than a generic failure.
  Future<void> _loadFailedItemError() async {
    const fallback =
        'Recipe extraction failed. The URL may not contain a recipe.';
    if (_importJobId == null) return;
    String message = fallback;
    bool consent = false;
    try {
      final response = await _apiClient.listImportItems(_importJobId!);
      final items = response.data['items'] as List? ?? [];
      if (items.isNotEmpty) {
        final item = items.first;
        consent = item['error_code'] == kAiConsentRequiredStringCode;
        message = consent
            ? kAiConsentPageNeedsAiMessage
            : (item['error_message'] as String?) ?? fallback;
      }
    } catch (e) {
      // The job already reported failure; this only refines the copy, so
      // the fallback stands. Logged, not swallowed.
      ErrorReporter.log('share_import_failed_item_lookup: $e');
    }
    if (!mounted) return;
    setState(() {
      _isImporting = false;
      _aiConsentRefused = consent;
      _error = message;
    });
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollCount = 0;
    _pollTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      _pollImportJob();
    });
  }

  Future<void> _pollImportJob() async {
    if (_importJobId == null || !mounted) return;

    _pollCount++;
    if (_pollCount > _maxPolls) {
      _pollTimer?.cancel();
      setState(() {
        _isImporting = false;
        _error = 'Import is taking longer than expected. Please try again later.';
      });
      return;
    }

    try {
      final response = await _apiClient.getImportJob(_importJobId!);
      if (!mounted) return;

      final status = response.data['status']?.toString();
      setState(() => _importStatus = status);

      if (status == 'awaiting_review' || status == 'completed') {
        _pollTimer?.cancel();
        await _loadImportItems();
      } else if (status == 'failed') {
        _pollTimer?.cancel();
        await _loadFailedItemError();
      }
    } catch (e) {
      // Keep polling on transient errors
    }
  }

  Future<void> _loadImportItems() async {
    if (_importJobId == null) return;

    try {
      final response = await _apiClient.listImportItems(_importJobId!);
      if (!mounted) return;

      final items = response.data['items'] as List? ?? [];
      if (items.isNotEmpty) {
        final item = items.first;
        setState(() {
          _importItem = item;
          _parsedRecipe = item['parsed_recipe'] as Map<String, dynamic>?;
          _isImporting = false;
        });
      } else {
        setState(() {
          _isImporting = false;
          _error = 'No recipe data was extracted from this URL.';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isImporting = false;
          _error = 'Could not load extracted recipe.';
          _errorDetail = ErrorReporter.detail(e);
        });
      }
    }
  }

  Future<void> _approve() async {
    if (_isApproving || _importItem == null) return;

    final itemId = _importItem!['id']?.toString();
    if (itemId == null) return;

    setState(() => _isApproving = true);
    try {
      HapticFeedback.selectionClick();
      await _apiClient.approveImportItem(itemId);
      if (mounted) {
        final bookName = _selectedBookName ?? 'your book';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Recipe saved to $bookName')),
        );
        _closeOrReturn();
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isApproving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save recipe.')),
        );
      }
    }
  }

  Future<void> _dismiss() async {
    if (_importItem != null) {
      final itemId = _importItem!['id']?.toString();
      if (itemId != null) {
        try {
          await _apiClient.skipImportItem(itemId);
        } catch (_) {}
      }
    }
    if (mounted) _closeOrReturn();
  }

  // Warm-launch users pop back to their prior screen; cold-launch users
  // (no nav stack under the share-import route) land on home. Uses
  // GoRouter.canPop — raw Navigator.canPop would be fooled by shell routes.
  void _closeOrReturn() {
    if (GoRouter.of(context).canPop()) {
      context.pop();
    } else {
      context.go('/');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Save Recipe'),
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: _closeOrReturn,
        ),
      ),
      body: _isImporting
          ? _buildProgress(colorScheme, textTheme)
          : _error != null
              ? _buildError(colorScheme, textTheme)
              : _parsedRecipe != null
                  ? _buildPreview(colorScheme, textTheme)
                  : _buildError(colorScheme, textTheme),
    );
  }

  Widget _buildProgress(ColorScheme colorScheme, TextTheme textTheme) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 24),
            Text(
              _importStatus == 'processing'
                  ? 'Extracting recipe...'
                  : 'Starting import...',
              style: textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              widget.initialUrl,
              style: textTheme.bodySmall?.copyWith(color: colorScheme.outline),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
            ),
            if (_selectedBookName != null) ...[
              const SizedBox(height: 16),
              Text(
                'Saving to $_selectedBookName',
                style: textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildError(ColorScheme colorScheme, TextTheme textTheme) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (_aiConsentRefused) ...[
              // aicns2: declined state — explanation + Settings, no Retry.
              Icon(Icons.auto_awesome_outlined,
                  size: 64, color: colorScheme.primary),
              const SizedBox(height: 16),
              AiFeaturesOffCard(
                feature: 'Importing from this link',
                message: _error,
              ),
              const SizedBox(height: 24),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  OutlinedButton(
                    onPressed: _closeOrReturn,
                    child: const Text('Close'),
                  ),
                  const SizedBox(width: 12),
                  FilledButton(
                    onPressed: () => openAiSettings(context),
                    child: const Text(kOpenAiSettingsLabel),
                  ),
                ],
              ),
            ] else ...[
              Icon(Icons.error_outline, size: 64, color: colorScheme.error),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colorScheme.errorContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  _error ?? 'Something went wrong.',
                  style: TextStyle(color: colorScheme.onErrorContainer),
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(height: 24),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  OutlinedButton(
                    onPressed: _closeOrReturn,
                    child: const Text('Close'),
                  ),
                  const SizedBox(width: 12),
                  FilledButton(
                    onPressed: _startImport,
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPreview(ColorScheme colorScheme, TextTheme textTheme) {
    final name = _parsedRecipe!['name'] ?? 'Untitled Recipe';
    final description = _parsedRecipe!['description'] as String?;
    final imageUrl = _parsedRecipe!['image_url'] as String?;
    final ingredients = _parsedRecipe!['ingredients'] as List? ?? [];
    final instructions = _parsedRecipe!['instructions'] as String?;
    final prepTime = _parsedRecipe!['prep_time_minutes'];
    final cookTime = _parsedRecipe!['cook_time_minutes'];
    final servings = _parsedRecipe!['servings'];
    final bookName = _selectedBookName ?? 'Recipe Book';

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // Image
              if (imageUrl != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: CachedNetworkImage(
                    imageUrl: imageUrl,
                    height: 200,
                    width: double.infinity,
                    fit: BoxFit.cover,
                    errorWidget: (_, _, _) => const SizedBox.shrink(),
                  ),
                ),
              if (imageUrl != null) const SizedBox(height: 16),

              // Name
              Text(
                name,
                style: textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              if (description != null) ...[
                const SizedBox(height: 8),
                Text(
                  description,
                  style: textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],

              // Metadata
              if (prepTime != null || cookTime != null || servings != null) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 12,
                  children: [
                    if (prepTime != null)
                      Chip(
                        avatar: const Icon(Icons.timer_outlined, size: 16),
                        label: Text('Prep ${prepTime}m'),
                        visualDensity: VisualDensity.compact,
                      ),
                    if (cookTime != null)
                      Chip(
                        avatar: const Icon(Icons.local_fire_department_outlined, size: 16),
                        label: Text('Cook ${cookTime}m'),
                        visualDensity: VisualDensity.compact,
                      ),
                    if (servings != null)
                      Chip(
                        avatar: const Icon(Icons.people_outline, size: 16),
                        label: Text('Serves $servings'),
                        visualDensity: VisualDensity.compact,
                      ),
                  ],
                ),
              ],

              // Saving to book
              if (_selectedBookName != null) ...[
                const SizedBox(height: 12),
                Text(
                  'Saving to $_selectedBookName',
                  style: textTheme.bodySmall?.copyWith(
                    color: colorScheme.outline,
                  ),
                ),
              ],

              // Ingredients
              if (ingredients.isNotEmpty) ...[
                const SizedBox(height: 24),
                Text(
                  'Ingredients (${ingredients.length})',
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                ...ingredients.map((ing) {
                  final text = ing is Map ? (ing['text'] ?? '') : ing.toString();
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('  \u2022  ', style: textTheme.bodyMedium),
                        Expanded(
                          child: Text(text, style: textTheme.bodyMedium),
                        ),
                      ],
                    ),
                  );
                }),
              ],

              // Instructions
              if (instructions != null && instructions.isNotEmpty) ...[
                const SizedBox(height: 24),
                Text(
                  'Instructions',
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Text(instructions, style: textTheme.bodyMedium),
              ],

              const SizedBox(height: 32),
            ],
          ),
        ),

        // Bottom action bar
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                OutlinedButton(
                  onPressed: _isApproving ? null : _dismiss,
                  child: const Text('Dismiss'),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _isApproving ? null : _approve,
                    icon: _isApproving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.check),
                    label: Text('Save to $bookName'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
