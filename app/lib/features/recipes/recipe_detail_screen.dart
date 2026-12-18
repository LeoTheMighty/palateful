import 'dart:async';
import 'dart:convert';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/di/injection.dart';
import '../../core/services/auth_service.dart';
import '../../core/theme/theme.dart';
import '../../core/utils/quantity_formatter.dart';
import '../../services/share_service.dart';
import '../../shared/widgets/default_change_sheet.dart';
import '../../shared/widgets/vibe_chip.dart';
import '../../shared/widgets/vibe_picker_sheet.dart';
import '../calendar/widgets/plan_meal_sheet.dart';
import '../recipe_books/providers/recipe_books_provider.dart';
import '../safety/services/user_safety_service.dart';
import '../safety/widgets/user_safety_actions.dart';
import '../shopping_cart/models/shopping_list.dart';
import '../shopping_cart/services/shopping_cart_service.dart';
import '../../core/services/error_reporter.dart';
import '../../core/state/mutation_failure_copy.dart';
import '../../core/state/mutation_snackbar.dart';
import '../recipe_books/services/recipe_book_service.dart';
import '../home/widgets/bulk_move_undo_toast.dart';
import 'providers/recipe_provider.dart';
import 'services/recipe_service.dart';
import 'widgets/meals_using_this_recipe.dart';
import 'widgets/recipe_book_pill_row.dart';
import '../../shared/widgets/error_banner.dart';

class RecipeDetailScreen extends ConsumerStatefulWidget {
  final String recipeId;

  const RecipeDetailScreen({super.key, required this.recipeId});

  @override
  ConsumerState<RecipeDetailScreen> createState() => _RecipeDetailScreenState();
}

class _RecipeDetailScreenState extends ConsumerState<RecipeDetailScreen> {
  Map<String, dynamic>? _recipe;
  Map<String, dynamic>? _debug;
  List<dynamic> _ingredients = [];
  List<dynamic> _notes = [];
  bool _isLoading = true;
  String? _error;
  String? _errorDetail;
  final Set<int> _checkedIngredients = {};
  bool _isFavorite = false;
  bool _isTogglingFavorite = false;
  bool _isMovingOrCopying = false;
  bool _isAddingNote = false;
  final _noteController = TextEditingController();
  final GlobalKey<RecipeBookPillRowState> _pillRowKey =
      GlobalKey<RecipeBookPillRowState>();
  int _currentServings = 0;
  int _originalServings = 0;

  @override
  void initState() {
    super.initState();
    _loadRecipe();
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _loadRecipe() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      // pfc-3: fetch through recipeProvider so reopening the same
      // recipe within ~5 minutes is served from cache (zero-network).
      // Mutations invalidate the provider via `invalidateRecipe`.
      final data = await ref.read(recipeProvider(widget.recipeId).future);
      if (mounted) {
        setState(() {
          _recipe = data;
          _ingredients = data['ingredients'] ?? [];
          _notes = (data['notes'] as List?) ?? [];
          _debug = data['debug'] as Map<String, dynamic>?;
          _isFavorite = data['is_favorite'] == true;
          _originalServings = (data['servings'] as int?) ?? 0;
          _currentServings = _originalServings;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Failed to load recipe: $e';
          _errorDetail = ErrorReporter.detail(e);
          _isLoading = false;
        });
      }
    }
  }

  void _showVibePicker() {
    showModalBottomSheet(
      context: context,
      builder: (_) => VibePickerSheet(
        primaryVibe: _recipe?['primary_vibe'] as String?,
        secondaryVibe: _recipe?['secondary_vibe'] as String?,
        onSave: _saveVibes,
      ),
    );
  }

  Future<void> _saveVibes(String? primary, String? secondary) async {
    // Optimistic update
    final oldPrimary = _recipe?['primary_vibe'];
    final oldSecondary = _recipe?['secondary_vibe'];
    setState(() {
      _recipe?['primary_vibe'] = primary;
      _recipe?['secondary_vibe'] = secondary;
    });

    try {
      await getIt<RecipeService>().updateRecipe(widget.recipeId, {
        'primary_vibe': primary ?? '',
        'secondary_vibe': secondary ?? '',
      });
      invalidateRecipe(ref, widget.recipeId);
    } catch (_) {
      // Revert on failure
      if (mounted) {
        setState(() {
          _recipe?['primary_vibe'] = oldPrimary;
          _recipe?['secondary_vibe'] = oldSecondary;
        });
        showMutationFailureSnackbar(
          context,
          MutationType.updateRecipe,
          () => _saveVibes(primary, secondary),
        );
      }
    }
  }

  Future<void> _toggleFavorite() async {
    if (_isTogglingFavorite) return;
    setState(() => _isTogglingFavorite = true);

    // Optimistic update
    final wasFavorite = _isFavorite;
    setState(() => _isFavorite = !_isFavorite);

    try {
      await getIt<RecipeService>().toggleFavorite(widget.recipeId);
      invalidateRecipe(ref, widget.recipeId);
    } catch (_) {
      if (mounted) {
        setState(() => _isFavorite = wasFavorite);
        showMutationFailureSnackbar(
          context,
          wasFavorite
              ? MutationType.unfavoriteRecipe
              : MutationType.favoriteRecipe,
          _toggleFavorite,
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isTogglingFavorite = false);
      }
    }
  }

  Future<void> _addIngredientsToCart() async {
    final recipeId = _recipe?['id'] as String?;
    if (recipeId == null) return;

    final service = getIt<ShoppingCartService>();
    final authService = getIt<AuthService>();
    List<ShoppingList> lists;
    try {
      lists = await service.getShoppingLists();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Failed to load shopping lists')),
      );
      return;
    }

    if (lists.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('No shopping lists — tap + to create one')),
      );
      return;
    }

    ShoppingList? selectedList;
    final defaultId = authService.defaultShoppingListId;

    if (defaultId != null) {
      // Use default list instantly
      final match = lists.where((l) => l.id == defaultId);
      if (match.isNotEmpty) {
        selectedList = match.first;
      } else {
        // Default list no longer accessible — clear stale default
        service.setDefaultShoppingList(null);
      }
    }
    if (selectedList == null && lists.length == 1) {
      selectedList = lists.first;
    } else if (selectedList == null) {
      // No default, multiple lists — show picker, then set chosen as default
      if (!mounted) return;
      selectedList = await showModalBottomSheet<ShoppingList>(
        context: context,
        builder: (context) => ListView.builder(
          itemCount: lists.length,
          itemBuilder: (context, i) => ListTile(
            leading: const Icon(Icons.shopping_cart_outlined),
            title: Text(lists[i].name.isEmpty ? 'Shopping List' : lists[i].name),
            subtitle: Text('${lists[i].uncheckedCount} items'),
            onTap: () => Navigator.of(context).pop(lists[i]),
          ),
        ),
      );
      if (selectedList != null) {
        // Set chosen list as default for future actions
        service.setDefaultShoppingList(selectedList.id);
      }
    }

    if (selectedList == null) return;
    if (!mounted) return;

    try {
      final scaleFactor = _originalServings > 0
          ? _currentServings / _originalServings
          : 1.0;
      final result = await service.populateFromRecipe(
        selectedList.id,
        recipeId,
        scaleFactor: scaleFactor,
      );
      if (!mounted) return;
      final count = result.itemsAdded;
      final listName = selectedList.name.isEmpty ? 'Shopping List' : selectedList.name;
      final hasOtherLists = lists.length > 1;
      final servingsNote = scaleFactor != 1.0
          ? ' for $_currentServings servings'
          : '';

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              'Added $count ingredient${count == 1 ? '' : 's'} to $listName$servingsNote'),
          action: hasOtherLists
              ? SnackBarAction(
                  label: 'Change',
                  onPressed: () {
                    if (!mounted) return;
                    showDefaultChangeSheet(
                      context: context,
                      lists: lists,
                      currentListId: selectedList!.id,
                    );
                  },
                )
              : null,
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Failed to add ingredients to cart')),
      );
    }
  }

  void _planForDate() {
    if (_recipe == null) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => PlanMealSheet(
        recipeId: widget.recipeId,
        recipeName: _recipe!['name'] as String,
      ),
    );
  }

  Future<void> _archiveRecipe() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Archive Recipe?'),
        content: const Text(
          'This recipe will be moved to your archive. You can restore it anytime.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Archive'),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    try {
      HapticFeedback.selectionClick();
      final bookId = _recipe?['recipe_book_id']?.toString() ?? '';
      await getIt<RecipeService>().archiveRecipe(
        widget.recipeId,
        bookId: bookId,
      );
      invalidateRecipe(ref, widget.recipeId);
      if (mounted) {
        context.pop();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Recipe archived')),
        );
      }
    } catch (_) {
      if (mounted) {
        showMutationFailureSnackbar(
          context,
          MutationType.archiveRecipe,
          _archiveRecipe,
        );
      }
    }
  }

  Future<Map<String, dynamic>?> _showBookPicker({String? excludeBookId}) async {
    try {
      final allBooks = await ref.read(recipeBooksProvider.future);
      final books = allBooks
          .where((b) => b['id']?.toString() != excludeBookId)
          .toList();

      if (!mounted) return null;
      if (books.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No other books available')),
        );
        return null;
      }

      return showModalBottomSheet<Map<String, dynamic>>(
        context: context,
        isScrollControlled: true,
        builder: (context) => ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.6,
          ),
          child: SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: Text(
                    'Choose a book',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: books.map((book) => ListTile(
                          leading: const Icon(Icons.menu_book_outlined),
                          title: Text(book['name'] ?? 'Untitled'),
                          subtitle: Text('${book['recipe_count'] ?? 0} recipes'),
                          onTap: () => Navigator.pop(context, book),
                        )).toList(),
                  ),
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not load books. Please try again.')),
        );
      }
      return null;
    }
  }

  /// True when the recipe's book is one the signed-in user is a member of
  /// but does not own. False while the books list loads, so Report never
  /// shows on the user's own recipe. `read`, not `watch`: it runs in the
  /// menu's itemBuilder, outside build; [build] watches the provider so it
  /// stays alive and current.
  bool get _isInSomeoneElsesBook {
    final bookId = _recipe?['recipe_book_id']?.toString();
    if (bookId == null) return false;
    final books = ref.read(recipeBooksProvider).value;
    if (books == null) return false;
    for (final b in books) {
      if (b['id']?.toString() == bookId) {
        final role = b['user_role'];
        return role != null && role != 'owner';
      }
    }
    return false;
  }

  /// recipe-bulk-org-4 — render the collapsed-by-default book pill row.
  /// Loaded async via [recipeBooksProvider]; while loading we render a
  /// slim placeholder so the layout doesn't jump when it pops in.
  Widget _buildBookPillRow() {
    final asyncBooks = ref.watch(recipeBooksProvider);
    final currentBookId = _recipe?['recipe_book_id']?.toString() ?? '';
    return asyncBooks.when(
      loading: () => const SizedBox(height: 32),
      error: (e, _) => const SizedBox.shrink(),
      data: (books) {
        final writable = books
            .where((b) =>
                b['user_role'] == 'owner' || b['user_role'] == 'editor')
            .toList();
        if (writable.isEmpty) return const SizedBox.shrink();
        return RecipeBookPillRow(
          key: _pillRowKey,
          books: writable,
          currentBookId: currentBookId,
          isWorking: _isMovingOrCopying,
          onSelect: _handleBookPillSelect,
        );
      },
    );
  }

  /// recipe-bulk-org-4 — handle a tap on a pill in the book pill row.
  /// `bookId == null` → user tapped "+ New book"; create one inline,
  /// then move the recipe into it.
  Future<void> _handleBookPillSelect(String? bookId) async {
    if (_isMovingOrCopying) return;
    if (bookId == null) {
      await _createBookAndMove();
      return;
    }
    final priorBookId = _recipe?['recipe_book_id']?.toString() ?? '';
    if (priorBookId == bookId) return;

    setState(() => _isMovingOrCopying = true);
    try {
      HapticFeedback.selectionClick();
      await getIt<RecipeService>().moveRecipe(
        widget.recipeId,
        bookId,
        oldBookId: priorBookId,
      );
      invalidateRecipe(ref, widget.recipeId);
      _pillRowKey.currentState?.collapse();
      if (!mounted) return;
      final destName = _bookNameFromBooks(bookId) ?? 'book';
      showBulkMoveUndoToast(
        context,
        movedCount: 1,
        destinationName: destName,
        onUndo: () => _undoSingleMove(priorBookId, bookId),
      );
    } catch (_) {
      if (mounted) {
        showMutationFailureSnackbar(
          context,
          MutationType.moveRecipe,
          () => _handleBookPillSelect(bookId),
        );
      }
    } finally {
      if (mounted) setState(() => _isMovingOrCopying = false);
    }
  }

  /// Inline-create flow for the "+ New book" pill. Prompts for a name,
  /// creates the book via [RecipeBookService], then moves the recipe
  /// into it (two sequential calls — accept the small flicker for v1).
  Future<void> _createBookAndMove() async {
    final controller = TextEditingController();
    try {
      final name = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('New book'),
          content: TextField(
            controller: controller,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              hintText: 'e.g. Weeknight dinners',
            ),
            onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () =>
                  Navigator.pop(ctx, controller.text.trim()),
              child: const Text('Create'),
            ),
          ],
        ),
      );
      if (name == null || name.isEmpty || !mounted) return;
      setState(() => _isMovingOrCopying = true);
      final created = await getIt<RecipeBookService>()
          .createRecipeBook({'name': name});
      final newId = created['id']?.toString();
      if (newId == null || newId.isEmpty) return;
      final priorBookId = _recipe?['recipe_book_id']?.toString() ?? '';
      await getIt<RecipeService>().moveRecipe(
        widget.recipeId,
        newId,
        oldBookId: priorBookId,
      );
      invalidateRecipe(ref, widget.recipeId);
      _pillRowKey.currentState?.collapse();
      if (!mounted) return;
      showBulkMoveUndoToast(
        context,
        movedCount: 1,
        destinationName: name,
        onUndo: () => _undoSingleMove(priorBookId, newId),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Couldn't create book")),
        );
      }
    } finally {
      controller.dispose();
      if (mounted) setState(() => _isMovingOrCopying = false);
    }
  }

  /// Inverse of a single-recipe move (story 4 undo).
  Future<void> _undoSingleMove(
    String priorBookId,
    String newBookId,
  ) async {
    if (_isMovingOrCopying || priorBookId.isEmpty) return;
    setState(() => _isMovingOrCopying = true);
    try {
      await getIt<RecipeService>().moveRecipe(
        widget.recipeId,
        priorBookId,
        oldBookId: newBookId,
      );
      invalidateRecipe(ref, widget.recipeId);
      if (mounted) {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Move undone')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Couldn't undo — try again")),
        );
      }
    } finally {
      if (mounted) setState(() => _isMovingOrCopying = false);
    }
  }

  String? _bookNameFromBooks(String bookId) {
    final asyncBooks = ref.read(recipeBooksProvider);
    return asyncBooks.maybeWhen(
      data: (list) {
        for (final b in list) {
          if (b['id']?.toString() == bookId) return b['name']?.toString();
        }
        return null;
      },
      orElse: () => null,
    );
  }

  Future<void> _copyRecipe() async {
    if (_isMovingOrCopying) return;
    final currentBookId = _recipe?['recipe_book_id']?.toString();
    final book = await _showBookPicker(excludeBookId: currentBookId);
    if (book == null) return;

    setState(() => _isMovingOrCopying = true);
    try {
      HapticFeedback.selectionClick();
      await getIt<RecipeService>().copyRecipe(widget.recipeId, book['id']);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Recipe copied to ${book['name']}')),
        );
      }
    } catch (_) {
      if (mounted) {
        showMutationFailureSnackbar(
          context,
          MutationType.forkRecipe,
          _copyRecipe,
        );
      }
    } finally {
      if (mounted) setState(() => _isMovingOrCopying = false);
    }
  }

  Future<Map<String, dynamic>?> _showOwnedBookPicker({String? excludeBookId}) async {
    try {
      final allBooks = await ref.read(recipeBooksProvider.future);
      final books = allBooks
          .where((b) =>
              b['id']?.toString() != excludeBookId &&
              b['user_role'] == 'owner')
          .toList();

      if (!mounted) return null;
      if (books.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No personal books available to fork into')),
        );
        return null;
      }

      return showModalBottomSheet<Map<String, dynamic>>(
        context: context,
        isScrollControlled: true,
        builder: (context) => ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.6,
          ),
          child: SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: Text(
                    'Fork into...',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: books.map((book) => ListTile(
                          leading: const Icon(Icons.menu_book_outlined),
                          title: Text(book['name'] ?? 'Untitled'),
                          subtitle: Text('${book['recipe_count'] ?? 0} recipes'),
                          onTap: () => Navigator.pop(context, book),
                        )).toList(),
                  ),
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not load books. Please try again.')),
        );
      }
      return null;
    }
  }

  Future<void> _forkRecipe() async {
    if (_isMovingOrCopying) return;
    final currentBookId = _recipe?['recipe_book_id']?.toString();
    final messenger = ScaffoldMessenger.of(context);
    final book = await _showOwnedBookPicker(excludeBookId: currentBookId);
    if (book == null) return;

    setState(() => _isMovingOrCopying = true);
    try {
      HapticFeedback.selectionClick();
      final forked =
          await getIt<RecipeService>().forkRecipe(widget.recipeId, book['id']);
      final forkedId = forked['id']?.toString();
      if (mounted && forkedId != null && forkedId.isNotEmpty) {
        messenger.showSnackBar(
          SnackBar(content: Text('Forked to ${book['name']}')),
        );
        context.push('/recipes/$forkedId');
      }
    } catch (_) {
      if (mounted) {
        showMutationFailureSnackbar(
          context,
          MutationType.forkRecipe,
          _forkRecipe,
        );
      }
    } finally {
      if (mounted) setState(() => _isMovingOrCopying = false);
    }
  }

  Future<void> _shareViaService() async {
    try {
      final shareService = ShareService();
      await shareService.shareRecipe(
        recipeId: widget.recipeId,
        recipeName: _recipe?['name'] ?? 'Recipe',
        context: context,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Failed to share — please try again')),
        );
      }
    }
  }

  void _startCooking() {
    final scaleFactor = _originalServings > 0
        ? _currentServings / _originalServings
        : 1.0;
    context.push(
      '/recipes/${widget.recipeId}/cook',
      extra: {'scaleFactor': scaleFactor},
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    // ugcrb2: keeps the books list alive for [_isInSomeoneElsesBook] even
    // for a viewer, who never gets the book pill row that also watches it.
    ref.watch(recipeBooksProvider);

    return Scaffold(
      floatingActionButton: !_isLoading && _error == null
          ? FloatingActionButton.extended(
              onPressed: _startCooking,
              icon: const Icon(Icons.restaurant),
              label: const Text('Start Cooking'),
            )
          : null,
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: colorScheme.errorContainer,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            _error!,
                            style: TextStyle(
                                color: colorScheme.onErrorContainer),
                            textAlign: TextAlign.center,
                          ),
                        ),
                        const SizedBox(height: 16),
                        ElevatedButton(
                          onPressed: _loadRecipe,
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  ),
                )
              : CustomScrollView(
                  slivers: [
                    // App Bar
                    SliverAppBar(
                      expandedHeight: _recipe?['image_url'] != null ? 200 : 0,
                      pinned: true,
                      leading: IconButton(
                        icon: const Icon(Icons.arrow_back),
                        onPressed: () => context.pop(),
                      ),
                      flexibleSpace: _recipe?['image_url'] != null
                          ? FlexibleSpaceBar(
                              background: CachedNetworkImage(
                                imageUrl: _recipe!['image_url'],
                                fit: BoxFit.cover,
                                placeholder: (context, url) => const Center(child: CircularProgressIndicator(strokeWidth: 2)),
                                errorWidget: (context, url, error) => Icon(Icons.broken_image, color: Theme.of(context).colorScheme.onSurfaceVariant),
                              ),
                            )
                          : null,
                      title: Text(_recipe?['name'] ?? 'Recipe'),
                      actions: [
                        IconButton(
                          icon: Icon(
                            _isFavorite ? Icons.favorite : Icons.favorite_border,
                            color: _isFavorite ? AppColors.favorite : null,
                          ),
                          onPressed: _toggleFavorite,
                        ),
                        if (_recipe?['can_edit'] == true)
                          IconButton(
                            icon: const Icon(Icons.edit_outlined),
                            onPressed: () async {
                              await context.push('/recipes/${widget.recipeId}/edit');
                              _loadRecipe();
                            },
                          ),
                        IconButton(
                          icon: const Icon(Icons.ios_share),
                          onPressed: _shareViaService,
                        ),
                        PopupMenuButton<String>(
                          onSelected: (value) {
                            if (value == 'add_to_cart') {
                              _addIngredientsToCart();
                            } else if (value == 'plan') {
                              _planForDate();
                            } else if (value == 'copy') {
                              _copyRecipe();
                            } else if (value == 'fork') {
                              _forkRecipe();
                            } else if (value == 'archive') {
                              _archiveRecipe();
                            } else if (value == 'report') {
                              showReportSheet(
                                context,
                                targetType: ReportTargetType.recipe,
                                targetId: widget.recipeId,
                                title:
                                    'Report "${_recipe?['name'] ?? 'this recipe'}"',
                              );
                            }
                          },
                          itemBuilder: (context) => [
                            const PopupMenuItem(
                              value: 'add_to_cart',
                              child: Row(
                                children: [
                                  Icon(Icons.shopping_cart_outlined),
                                  SizedBox(width: 8),
                                  Text('Add to Cart'),
                                ],
                              ),
                            ),
                            const PopupMenuItem(
                              value: 'plan',
                              child: Row(
                                children: [
                                  Icon(Icons.calendar_today_outlined),
                                  SizedBox(width: 8),
                                  Text('Plan for...'),
                                ],
                              ),
                            ),
                            // recipe-bulk-org-4: Move-to-Book is now
                            // surfaced as a tap-to-reveal pill row
                            // beneath the title — see _buildBookPillRow.
                            const PopupMenuItem(
                              value: 'copy',
                              child: Row(
                                children: [
                                  Icon(Icons.copy_outlined),
                                  SizedBox(width: 8),
                                  Text('Copy to Book...'),
                                ],
                              ),
                            ),
                            const PopupMenuItem(
                              value: 'fork',
                              child: Row(
                                children: [
                                  Icon(Icons.call_split_outlined),
                                  SizedBox(width: 8),
                                  Text('Make My Copy'),
                                ],
                              ),
                            ),
                            // ugcrb2: a recipe in a book someone else owns
                            // is someone else's content — it can be reported.
                            if (_isInSomeoneElsesBook)
                              const PopupMenuItem(
                                value: 'report',
                                child: Row(
                                  children: [
                                    Icon(Icons.flag_outlined),
                                    SizedBox(width: 8),
                                    Text('Report recipe'),
                                  ],
                                ),
                              ),
                            if (_recipe?['can_edit'] == true)
                              PopupMenuItem(
                                value: 'archive',
                                child: Row(
                                  children: [
                                    Icon(Icons.archive_outlined,
                                        color: Theme.of(context).colorScheme.error),
                                    const SizedBox(width: 8),
                                    Text('Archive',
                                        style: TextStyle(
                                            color: Theme.of(context).colorScheme.error)),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),

                    // Content
                    SliverPadding(
                      padding: const EdgeInsets.all(16),
                      sliver: SliverList(
                        delegate: SliverChildListDelegate([
                          // recipe-bulk-org-4: tap-to-reveal book picker
                          // pill row. Replaces the old "Move to Book..."
                          // popup-menu modal.
                          if (_recipe?['can_edit'] == true) ...[
                            _buildBookPillRow(),
                            const SizedBox(height: 12),
                          ],
                          // Lineage badge (fork provenance)
                          if (_recipe?['forked_from_recipe_name'] != null) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: colorScheme.secondaryContainer,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.call_split_outlined,
                                      size: 14, color: colorScheme.onSecondaryContainer),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      'Forked from: ${_recipe!['forked_from_recipe_name']} (${_recipe!['forked_from_book_name'] ?? 'unknown book'})',
                                      style: textTheme.labelSmall?.copyWith(
                                          color: colorScheme.onSecondaryContainer),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),
                          ],

                          // Recipe info
                          if (_recipe?['description'] != null) ...[
                            Text(
                              _recipe!['description'],
                              style: textTheme.bodyLarge?.copyWith(
                                  color: colorScheme.onSurfaceVariant),
                            ),
                            const SizedBox(height: 16),
                          ],

                          // Vibes (tappable for override)
                          if (_recipe?['primary_vibe'] != null ||
                              (_recipe?['can_edit'] == true)) ...[
                            if (_recipe?['primary_vibe'] != null)
                              VibeChips(
                                primaryVibe:
                                    _recipe!['primary_vibe'] as String?,
                                secondaryVibe:
                                    _recipe!['secondary_vibe'] as String?,
                                large: true,
                                onTap: _recipe?['can_edit'] == true
                                    ? _showVibePicker
                                    : null,
                              )
                            else if (_recipe?['can_edit'] == true)
                              GestureDetector(
                                onTap: _showVibePicker,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .surfaceContainerHighest,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    '+ Add vibe',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ),
                            const SizedBox(height: 12),
                          ],

                          // Time and servings
                          Wrap(
                            spacing: 16,
                            runSpacing: 8,
                            children: [
                              if (_recipe?['prep_time'] != null)
                                _InfoChip(
                                  icon: Icons.timer_outlined,
                                  label: 'Prep: ${_recipe!['prep_time']} min',
                                ),
                              if (_recipe?['cook_time'] != null)
                                _InfoChip(
                                  icon: Icons.local_fire_department_outlined,
                                  label: 'Cook: ${_recipe!['cook_time']} min',
                                ),
                            ],
                          ),
                          if (_originalServings > 0) ...[
                            const SizedBox(height: 12),
                            _ServingScaler(
                              currentServings: _currentServings,
                              originalServings: _originalServings,
                              onChanged: (value) =>
                                  setState(() => _currentServings = value),
                              onReset: () =>
                                  setState(() => _currentServings = _originalServings),
                            ),
                          ],
                          // Version history badge
                          if ((_recipe?['version_count'] as int? ?? 0) > 0) ...[
                            const SizedBox(height: 12),
                            GestureDetector(
                              onTap: () => context.push(
                                '/recipes/${widget.recipeId}/versions',
                                extra: {'recipeName': _recipe?['name'] ?? ''},
                              ),
                              child: _InfoChip(
                                icon: Icons.history,
                                label: 'v${_recipe!['version_count']} — tap to view history',
                              ),
                            ),
                          ],
                          const SizedBox(height: 24),

                          // Ingredients section
                          Text(
                            'Ingredients',
                            style: textTheme.titleLarge,
                          ),
                          const SizedBox(height: 8),
                          ...() {
                            final scaleFactor = _originalServings > 0
                                ? _currentServings / _originalServings
                                : 1.0;
                            return _ingredients.asMap().entries.map((entry) {
                            final index = entry.key;
                            final ing = entry.value;
                            final ingredientInfo = ing['ingredient'];
                            final qty = scaleQuantityDisplay(
                                ing['quantity_display'] as String?, scaleFactor);
                            return CheckboxListTile(
                              value: _checkedIngredients.contains(index),
                              onChanged: (checked) {
                                setState(() {
                                  if (checked == true) {
                                    _checkedIngredients.add(index);
                                  } else {
                                    _checkedIngredients.remove(index);
                                  }
                                });
                              },
                              title: Text(
                                '$qty ${ing['unit_display']} ${ingredientInfo?['canonical_name'] ?? 'Unknown'}',
                                style: _checkedIngredients.contains(index)
                                    ? TextStyle(
                                        decoration: TextDecoration.lineThrough,
                                        color: colorScheme.outline,
                                      )
                                    : null,
                              ),
                              subtitle: ing['notes'] != null
                                  ? Text(ing['notes'])
                                  : null,
                              controlAffinity: ListTileControlAffinity.leading,
                              contentPadding: EdgeInsets.zero,
                            );
                          });
                          }(),
                          const SizedBox(height: 24),

                          // md-6: "Used in these Meals" cross-lookup row.
                          // Hides entirely on empty / error — zero-regression.
                          MealsUsingThisRecipe(recipeId: widget.recipeId),

                          // Steps section (structured) or legacy instructions fallback
                          if ((_recipe?['steps'] as List?)?.isNotEmpty == true) ...[
                            Text(
                              'Steps',
                              style: textTheme.titleLarge,
                            ),
                            const SizedBox(height: 8),
                            ...(_recipe!['steps'] as List).asMap().entries.map((entry) {
                              final index = entry.key;
                              final step = entry.value;
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Container(
                                      width: 32,
                                      height: 32,
                                      decoration: BoxDecoration(
                                        color: colorScheme.surfaceContainerHighest,
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Center(
                                        child: Text(
                                          '${index + 1}',
                                          style: textTheme.bodyMedium?.copyWith(
                                            fontWeight: FontWeight.w600,
                                            color: colorScheme.secondary,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Padding(
                                        padding: const EdgeInsets.only(top: 6),
                                        child: Text(
                                          step['instruction'] ?? '',
                                          style: textTheme.bodyLarge
                                              ?.copyWith(height: 1.5),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            }),
                          ] else if (_recipe?['instructions'] != null) ...[
                            Text(
                              'Instructions',
                              style: textTheme.titleLarge,
                            ),
                            const SizedBox(height: 8),
                            Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: colorScheme.surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                    color: colorScheme.outlineVariant),
                              ),
                              child: Text(
                                _recipe!['instructions'],
                                style: textTheme.bodyLarge
                                    ?.copyWith(height: 1.6),
                              ),
                            ),
                          ],
                          const SizedBox(height: 24),

                          // Tags section
                          if ((_recipe?['tags'] as List?)?.isNotEmpty == true) ...[
                            Text(
                              'Tags',
                              style: textTheme.titleLarge,
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              children: (_recipe!['tags'] as List)
                                  .map((tag) => Chip(
                                        label: Text(tag.toString()),
                                        backgroundColor: colorScheme
                                            .surfaceContainerHighest,
                                      ))
                                  .toList(),
                            ),
                            const SizedBox(height: 24),
                          ],

                          // Source URL
                          if (_recipe?['source_url'] != null &&
                              (_recipe!['source_url'] as String).isNotEmpty) ...[
                            InkWell(
                              onTap: () => launchUrl(
                                Uri.parse(_recipe!['source_url']),
                                mode: LaunchMode.externalApplication,
                              ),
                              child: Row(
                                children: [
                                  Icon(Icons.link,
                                      size: 18, color: colorScheme.secondary),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      _recipe!['source_url'],
                                      style: TextStyle(
                                        color: colorScheme.secondary,
                                        decoration: TextDecoration.underline,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 24),
                          ],

                          // Notes section — visible to all recipe members
                          ...[
                            Text('Notes', style: textTheme.titleLarge),
                            const SizedBox(height: 8),
                            ..._notes.map((note) => _buildNoteCard(note as Map<String, dynamic>, colorScheme, textTheme)),
                            const SizedBox(height: 12),
                            _buildAddNoteInput(colorScheme),
                            const SizedBox(height: 24),
                          ],

                          if (_debug != null)
                            _buildDebugCard(colorScheme, textTheme),

                          const SizedBox(height: 32),
                        ]),
                      ),
                    ),
                  ],
                ),
    );
  }

  Widget _buildDebugCard(ColorScheme colorScheme, TextTheme textTheme) {
    final debug = _debug!;
    final raw = debug['raw_data'];
    final parsed = debug['parsed_recipe'];
    final edits = debug['user_edits'];
    const encoder = JsonEncoder.withIndent('  ');

    String pretty(Object? value) =>
        value == null ? 'null' : encoder.convert(value);

    Widget kv(String label, Object? value) => Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text(
            '$label: ${value ?? "—"}',
            style: textTheme.bodySmall?.copyWith(
              fontFamily: 'monospace',
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        );

    Widget jsonBlock(String title, Object? value) => Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: textTheme.labelMedium
                    ?.copyWith(color: colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 4),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: colorScheme.surface,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: SelectableText(
                  pretty(value),
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 11,
                  ),
                ),
              ),
            ],
          ),
        );

    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Container(
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: colorScheme.outlineVariant),
        ),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 12),
          childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          leading: Icon(Icons.bug_report, color: colorScheme.onSurfaceVariant),
          title: Text('Parser debug', style: textTheme.titleMedium),
          subtitle: Text(
            'admin only · import_item ${debug['import_item_id']}',
            style: textTheme.bodySmall
                ?.copyWith(color: colorScheme.onSurfaceVariant),
          ),
          children: [
            kv('status', debug['status']),
            kv('source_type', debug['source_type']),
            kv('source_reference', debug['source_reference']),
            kv('source_url', debug['source_url']),
            kv('last_successful_stage', debug['last_successful_stage']),
            kv('error_code', debug['error_code']),
            kv('error_message', debug['error_message']),
            jsonBlock('raw_data', raw),
            jsonBlock('parsed_recipe', parsed),
            jsonBlock('user_edits', edits),
          ],
        ),
      ),
    );
  }

  Widget _buildNoteCard(Map<String, dynamic> note, ColorScheme colorScheme, TextTheme textTheme) {
    // Show delete for all members — backend enforces authorization
    // (creator OR book owner may delete; editor on others' notes will get 403 with snackbar)
    const canDelete = true;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(note['body'] as String, style: textTheme.bodyMedium),
                  const SizedBox(height: 4),
                  Text(
                    _formatNoteDate(note['created_at'] as String?),
                    style: textTheme.labelSmall?.copyWith(color: colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            if (canDelete)
              IconButton(
                icon: Icon(Icons.delete_outline, size: 18, color: colorScheme.onSurfaceVariant),
                onPressed: () => _deleteNote(note['id'] as String),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                visualDensity: VisualDensity.compact,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildAddNoteInput(ColorScheme colorScheme) {
    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: _noteController,
            decoration: const InputDecoration(hintText: 'Add a note...'),
            maxLines: null,
            textInputAction: TextInputAction.newline,
          ),
        ),
        IconButton(
          icon: _isAddingNote
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.send),
          onPressed: _isAddingNote ? null : _submitNote,
        ),
      ],
    );
  }

  Future<void> _submitNote() async {
    final body = _noteController.text.trim();
    if (body.isEmpty) return;
    setState(() => _isAddingNote = true);
    try {
      final newNote =
          await getIt<RecipeService>().addRecipeNote(widget.recipeId, body);
      invalidateRecipe(ref, widget.recipeId);
      if (mounted) {
        setState(() {
          _notes = [..._notes, newNote];
          _isAddingNote = false;
        });
        _noteController.clear();
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isAddingNote = false);
        showMutationFailureSnackbar(
          context,
          MutationType.updateRecipe,
          _submitNote,
        );
      }
    }
  }

  Future<void> _deleteNote(String noteId) async {
    try {
      await getIt<RecipeService>().deleteRecipeNote(widget.recipeId, noteId);
      invalidateRecipe(ref, widget.recipeId);
      if (mounted) {
        setState(() {
          _notes = _notes.where((n) => (n as Map)['id'] != noteId).toList();
        });
      }
    } catch (_) {
      if (mounted) {
        showMutationFailureSnackbar(
          context,
          MutationType.updateRecipe,
          () => _deleteNote(noteId),
        );
      }
    }
  }

  String _formatNoteDate(String? isoDate) {
    if (isoDate == null) return '';
    try {
      final dt = DateTime.parse(isoDate).toLocal();
      final now = DateTime.now();
      final diff = now.difference(dt);
      if (diff.inMinutes < 1) return 'just now';
      if (diff.inHours < 1) return '${diff.inMinutes}m ago';
      if (diff.inDays < 1) return '${diff.inHours}h ago';
      if (diff.inDays < 7) return '${diff.inDays}d ago';
      return '${dt.day}/${dt.month}/${dt.year}';
    } catch (_) {
      return isoDate;
    }
  }
}

class _ServingScaler extends StatelessWidget {
  final int currentServings;
  final int originalServings;
  final ValueChanged<int> onChanged;
  final VoidCallback onReset;

  const _ServingScaler({
    required this.currentServings,
    required this.originalServings,
    required this.onChanged,
    required this.onReset,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isScaled = currentServings != originalServings;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: isScaled
            ? colorScheme.primaryContainer.withValues(alpha: 0.5)
            : colorScheme.secondaryContainer.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.people_outline, size: 16, color: colorScheme.secondary),
          const SizedBox(width: 6),
          Text(
            'Serves',
            style: TextStyle(
              color: colorScheme.secondary,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(width: 8),
          _RoundButton(
            icon: Icons.remove,
            onTap: currentServings > 1
                ? () => onChanged(currentServings - 1)
                : null,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              '$currentServings',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: colorScheme.onSurface,
              ),
            ),
          ),
          _RoundButton(
            icon: Icons.add,
            onTap: currentServings < 99
                ? () => onChanged(currentServings + 1)
                : null,
          ),
          if (isScaled) ...[
            const SizedBox(width: 8),
            GestureDetector(
              onTap: onReset,
              child: Icon(Icons.refresh,
                  size: 18, color: colorScheme.secondary),
            ),
          ],
        ],
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;

  const _RoundButton({required this.icon, this.onTap});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final enabled = onTap != null;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 28,
        height: 28,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: enabled
              ? colorScheme.secondary.withValues(alpha: 0.15)
              : colorScheme.onSurface.withValues(alpha: 0.05),
        ),
        child: Icon(
          icon,
          size: 16,
          color: enabled
              ? colorScheme.secondary
              : colorScheme.onSurface.withValues(alpha: 0.3),
        ),
      ),
    );
  }
}

class _InfoChip extends StatelessWidget {
  final IconData icon;
  final String label;

  const _InfoChip({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: colorScheme.secondaryContainer.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: colorScheme.secondary),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              color: colorScheme.secondary,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

