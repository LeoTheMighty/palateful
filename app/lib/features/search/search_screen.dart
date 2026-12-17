import 'dart:async';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/di/injection.dart';
import '../../core/services/api_client.dart';
import '../../core/services/error_reporter.dart';
import '../../core/state/mutation_bus.dart';
import '../../shared/widgets/error_banner.dart';
import '../ai_consent/ai_consent_gate.dart';
import '../profile/providers/profile_provider.dart';
import '../safety/services/user_safety_service.dart';
import '../safety/widgets/user_safety_actions.dart';
import 'widgets/meal_search_tile.dart';

class SearchScreen extends StatefulWidget {
  /// Optional query to pre-populate the search field — used by the pantry
  /// "Use me up" CTA (pantry-7). Null when opened directly.
  final String? initialQuery;

  const SearchScreen({super.key, this.initialQuery});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _apiClient = getIt<ApiClient>();
  final _searchController = TextEditingController();
  Timer? _debounce;

  bool _isLoading = false;
  String? _error;
  String? _errorDetail;
  List<dynamic> _myRecipes = [];
  List<dynamic> _publicRecipes = [];
  List<dynamic> _users = [];
  // md-5: Meals render in a dedicated "My Meals" section between My and
  // Public Recipes.
  List<dynamic> _myMeals = [];
  bool _hasSearched = false;

  // Filter state — reset when query text changes
  String? _filterBookId;
  Set<String> _filterTags = {};
  int? _maxTotalTime;

  /// ugcrb2: a block hides each user from the other's search (ugcrb1), so
  /// drop them — and public recipes from their books — from the results
  /// on screen instead of waiting for the next query.
  StreamSubscription<MutationEvent>? _blockSub;

  @override
  void initState() {
    super.initState();
    _blockSub = mutationBusStream().listen((event) {
      if (event is! UserBlocked || !mounted) return;
      setState(() {
        _users = _users.where((u) => u['id']?.toString() != event.userId).toList();
        _publicRecipes = _publicRecipes
            .where((r) => r['owner']?['id']?.toString() != event.userId)
            .toList();
      });
    });
    final initial = widget.initialQuery?.trim();
    if (initial != null && initial.isNotEmpty) {
      _searchController.text = initial;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _performSearch(initial);
      });
    }
  }

  @override
  void dispose() {
    _blockSub?.cancel();
    _searchController.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  void _onSearchChanged(String query) {
    _debounce?.cancel();
    // Reset stale filters when user types a new query
    setState(() {
      _filterBookId = null;
      _filterTags.clear();
      _maxTotalTime = null;
    });
    if (query.length < 2) {
      setState(() {
        _myRecipes = [];
        _publicRecipes = [];
        _users = [];
        _myMeals = [];
        _hasSearched = false;
        _error = null;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 300), () {
      _performSearch(query);
    });
  }

  void _onFilterChanged() {
    _performSearch(_searchController.text);
  }

  Future<void> _performSearch(String query) async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final response = await _apiClient.search(
        query,
        bookId: _filterBookId,
        tags: _filterTags.isEmpty ? null : _filterTags.toList(),
        maxPrepTime: _maxTotalTime,
        maxCookTime: _maxTotalTime,
        // md-5: opt in to the new meals tier. The backend's scope parser
        // falls back to legacy behaviour on unknown values, so this is
        // safe even if the server hasn't been upgraded yet (md-1).
        scope: 'recipes,meals',
      );
      if (mounted) {
        setState(() {
          _myRecipes = response.data['my_recipes'] ?? [];
          _publicRecipes = response.data['public_recipes'] ?? [];
          _users = response.data['users'] ?? [];
          _myMeals = response.data['my_meals'] ?? [];
          _isLoading = false;
          _hasSearched = true;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Search failed: $e';
          _errorDetail = ErrorReporter.detail(e);
          _isLoading = false;
          _hasSearched = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.pop(),
        ),
        title: TextField(
          controller: _searchController,
          autofocus: true,
          decoration: InputDecoration(
            hintText: 'Search recipes, people...',
            border: InputBorder.none,
            hintStyle: TextStyle(color: colorScheme.onSurfaceVariant),
          ),
          style: const TextStyle(fontSize: 16),
          onChanged: _onSearchChanged,
        ),
        actions: [
          if (_searchController.text.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.close, size: 20),
              onPressed: () {
                _searchController.clear();
                _onSearchChanged('');
              },
            ),
        ],
      ),
      body: Column(
        children: [
          // aicns2: without AI consent the server answers with the exact
          // and fuzzy tiers only (no query embedding). Say so once, above
          // the results, with the path to Settings — the search itself
          // still works.
          if (_hasSearched && !_isLoading && _error == null)
            const AiConsentBlockedBanner(
              feature: 'Smart search',
              message: kSmartSearchOffMessage,
              dense: true,
              padding: EdgeInsets.fromLTRB(12, 8, 12, 0),
            ),
          if (_hasSearched && !_isLoading && (_myRecipes.isNotEmpty || _publicRecipes.isNotEmpty))
            _buildFilterRow(),
          Expanded(child: _buildBody()),
        ],
      ),
    );
  }

  List<MapEntry<String, String>> _availableBooks() {
    final seen = <String>{};
    final books = <MapEntry<String, String>>[];
    for (final r in _myRecipes) {
      final id = r['recipe_book_id'] as String?;
      final name = r['recipe_book_name'] as String?;
      if (id != null && name != null && seen.add(id)) {
        books.add(MapEntry(id, name));
      }
    }
    return books;
  }

  List<String> _availableTags() {
    final tagCounts = <String, int>{};
    for (final r in [..._myRecipes, ..._publicRecipes]) {
      for (final tag in (r['tags'] as List? ?? [])) {
        final t = tag as String;
        tagCounts[t] = (tagCounts[t] ?? 0) + 1;
      }
    }
    final sorted = tagCounts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return sorted.take(10).map((e) => e.key).toList();
  }

  Widget _buildFilterRow() {
    final availableBooks = _availableBooks();
    final availableTags = _availableTags();
    const timeOptions = [15, 30, 60];

    if (availableBooks.isEmpty && availableTags.isEmpty) {
      return const SizedBox.shrink();
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        children: [
          for (final entry in availableBooks)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: FilterChip(
                label: Text(entry.value),
                selected: _filterBookId == entry.key,
                onSelected: (selected) {
                  setState(() {
                    _filterBookId = selected ? entry.key : null;
                  });
                  _onFilterChanged();
                },
              ),
            ),
          for (final t in timeOptions)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: FilterChip(
                label: Text('≤${t}min'),
                selected: _maxTotalTime == t,
                onSelected: (selected) {
                  setState(() {
                    _maxTotalTime = selected ? t : null;
                  });
                  _onFilterChanged();
                },
              ),
            ),
          for (final tag in availableTags)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: FilterChip(
                label: Text('#$tag'),
                selected: _filterTags.contains(tag),
                onSelected: (selected) {
                  setState(() {
                    if (selected) {
                      _filterTags.add(tag);
                    } else {
                      _filterTags.remove(tag);
                    }
                  });
                  _onFilterChanged();
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    final colorScheme = Theme.of(context).colorScheme;

    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            _error!,
            style: TextStyle(color: colorScheme.onSurfaceVariant),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    if (!_hasSearched) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              'Search your recipes',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Find recipes by name, ingredient, or tag',
              style: TextStyle(color: colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      );
    }

    final hasResults = _myRecipes.isNotEmpty ||
        _publicRecipes.isNotEmpty ||
        _users.isNotEmpty ||
        _myMeals.isNotEmpty;

    if (!hasResults) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.search_off, size: 48, color: colorScheme.outline),
            const SizedBox(height: 16),
            Text(
              'No results for "${_searchController.text}"',
              style: TextStyle(
                color: colorScheme.onSurfaceVariant,
                fontSize: 16,
              ),
            ),
          ],
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 8),
      children: [
        if (_myRecipes.isNotEmpty) ...[
          _buildSectionHeader('My Recipes'),
          ..._myRecipes.map((r) => _buildRecipeTile(r, isPublic: false)),
        ],
        if (_myMeals.isNotEmpty) ...[
          _buildSectionHeader('My Meals'),
          ..._myMeals.map(_buildMealTile),
        ],
        if (_publicRecipes.isNotEmpty) ...[
          _buildSectionHeader('Public Recipes'),
          ..._publicRecipes.map((r) => _buildRecipeTile(r, isPublic: true)),
        ],
        if (_users.isNotEmpty) ...[
          _buildSectionHeader('People'),
          ..._users.map(_buildUserTile),
        ],
      ],
    );
  }

  Widget _buildSectionHeader(String title) {
    final colorScheme = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Text(
        title.toUpperCase(),
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: colorScheme.outline,
          letterSpacing: 0.8,
        ),
      ),
    );
  }

  Widget _buildRecipeTile(dynamic recipe, {required bool isPublic}) {
    final colorScheme = Theme.of(context).colorScheme;
    final prepTime = recipe['prep_time'] as int?;
    final cookTime = recipe['cook_time'] as int?;
    final totalTime = (prepTime ?? 0) + (cookTime ?? 0);
    final bookName = recipe['recipe_book_name'] as String? ?? '';
    final ingredients = (recipe['ingredients'] as List?)?.cast<String>() ?? [];

    String contextLine = bookName;
    if (isPublic) {
      final owner = recipe['owner'];
      final username = owner?['username'] as String?;
      if (username != null) {
        contextLine = 'by @$username';
      }
    }
    if (totalTime > 0) {
      contextLine += ' · ${totalTime}m';
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Card(
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: InkWell(
          onTap: () => context.push('/recipes/${recipe['id']}'),
          child: SizedBox(
            height: 100,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Photo-dominant image: 100×100
                SizedBox(
                  width: 100,
                  child: recipe['image_url'] != null
                      ? CachedNetworkImage(
                          imageUrl: recipe['image_url'] as String,
                          fit: BoxFit.cover,
                          placeholder: (context, url) => _buildRecipeIcon(size: 100),
                          errorWidget: (context, url, error) => _buildRecipeIcon(size: 100),
                        )
                      : _buildRecipeIcon(size: 100),
                ),

                // Recipe details
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          recipe['name'] as String? ?? 'Untitled',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (contextLine.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            contextLine,
                            style: TextStyle(
                              fontSize: 12,
                              color: colorScheme.outline,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                        if (ingredients.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            ingredients.take(3).join(', '),
                            style: TextStyle(
                              fontSize: 12,
                              color: colorScheme.outline,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),

                // ugcrb2: someone else's public recipe → Report / Block.
                if (isPublic)
                  _PublicRecipeMenu(recipe: recipe as Map)
                else
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Icon(Icons.chevron_right, color: colorScheme.outline),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRecipeIcon({double size = 100}) {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      width: size,
      height: size,
      color: colorScheme.primaryContainer,
      child: Icon(
        Icons.restaurant,
        size: size * 0.4,
        color: colorScheme.onSurfaceVariant,
      ),
    );
  }

  Widget _buildMealTile(dynamic meal) {
    final matched = meal['matched_component'];
    final matchedName =
        matched is Map ? matched['name'] as String? : null;
    final images = ((meal['top_component_image_urls'] as List?) ?? [])
        .cast<String>()
        .toList();
    return MealSearchTile(
      mealId: meal['id'] as String,
      name: meal['name'] as String,
      bookName: meal['recipe_book_name'] as String?,
      componentCount: (meal['component_count'] as num?)?.toInt() ?? 0,
      componentImageUrls: images,
      matchedComponentName: matchedName,
      onTap: () => context.push('/meals/${meal['id']}'),
    );
  }

  Widget _buildUserTile(dynamic user) {
    final colorScheme = Theme.of(context).colorScheme;
    final username = user['username'] as String?;
    final name = user['name'] as String?;
    final status = user['friendship_status'] as String? ?? 'none';

    String statusLabel = '';
    if (status == 'friends') statusLabel = 'Friends';
    if (status == 'request_sent') statusLabel = 'Request sent';
    if (status == 'request_received') statusLabel = 'Pending';

    return ListTile(
      leading: CircleAvatar(
        radius: 24,
        backgroundColor: colorScheme.primaryContainer,
        backgroundImage:
            user['picture'] != null ? NetworkImage(user['picture']) : null,
        child: user['picture'] == null
            ? Icon(Icons.person, color: colorScheme.onSurfaceVariant)
            : null,
      ),
      title: Text(username != null ? '@$username' : 'Unknown'),
      subtitle: Row(
        children: [
          if (name != null)
            Flexible(
              child: Text(
                name,
                style: TextStyle(
                  color: colorScheme.outline,
                  fontSize: 13,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          if (name != null && statusLabel.isNotEmpty)
            Text(
              ' · ',
              style: TextStyle(color: colorScheme.outline, fontSize: 13),
            ),
          if (statusLabel.isNotEmpty)
            Text(
              statusLabel,
              style: TextStyle(
                color: colorScheme.outline,
                fontSize: 13,
              ),
            ),
        ],
      ),
      // ugcrb2: there is no user profile screen yet, so Report and Block
      // live on the row itself.
      trailing: UserSafetyMenu(
        userId: user['id']?.toString() ?? '',
        displayName: userDisplayName(username: username, name: name),
      ),
    );
  }
}

/// "⋮" on a public recipe from someone else's book: report the recipe,
/// and report or block the book's owner.
class _PublicRecipeMenu extends ConsumerWidget {
  const _PublicRecipeMenu({required this.recipe});

  final Map recipe;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recipeId = recipe['id']?.toString() ?? '';
    final recipeName = recipe['name'] as String? ?? 'this recipe';
    final owner = recipe['owner'];
    final ownerId = owner is Map ? owner['id']?.toString() : null;
    final ownerName =
        userDisplayName(username: owner is Map ? owner['username'] as String? : null);
    final me = ref.watch(profileProvider).value?['id']?.toString();
    final canActOnOwner = ownerId != null && ownerId.isNotEmpty && ownerId != me;

    return PopupMenuButton<String>(
      key: Key('public_recipe_menu_$recipeId'),
      tooltip: 'Report',
      icon: const Icon(Icons.more_vert),
      onSelected: (value) {
        if (value == 'report_recipe') {
          showReportSheet(
            context,
            targetType: ReportTargetType.recipe,
            targetId: recipeId,
            title: 'Report "$recipeName"',
          );
          return;
        }
        handleUserSafetySelection(
          context,
          value,
          userId: ownerId ?? '',
          displayName: ownerName,
        );
      },
      itemBuilder: (context) => [
        const PopupMenuItem<String>(
          value: 'report_recipe',
          child: Row(
            children: [
              Icon(Icons.flag_outlined),
              SizedBox(width: 8),
              Text('Report recipe'),
            ],
          ),
        ),
        if (canActOnOwner) ...userSafetyMenuItems(context, ownerName),
      ],
    );
  }
}
