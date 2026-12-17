import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../../core/di/injection.dart';
import 'package:palateful/core/config/environment.dart' show kE2EMode;
import '../../../core/theme/theme.dart';
import '../../../services/share_service.dart';
import '../models/shopping_list.dart';
import '../models/shopping_list_item.dart';
import '../services/shopping_cart_service.dart';
import '../widgets/member_presence.dart';
import '../widgets/shopping_list_item_tile.dart';
import '../../../core/services/error_reporter.dart';
import '../../../core/state/mutation_bus.dart';
import '../../pantry/services/pantry_service.dart';
import '../../../shared/widgets/error_banner.dart';

/// Full screen shopping list view.
class ShoppingListScreen extends StatefulWidget {
  final String listId;

  const ShoppingListScreen({
    super.key,
    required this.listId,
  });

  @override
  State<ShoppingListScreen> createState() => _ShoppingListScreenState();
}

class _ShoppingListScreenState extends State<ShoppingListScreen> {
  final ShoppingCartService _service = getIt<ShoppingCartService>();

  ShoppingList? _list;
  List<OnlineUser> _onlineUsers = [];
  bool _isLoading = true;
  String? _error;
  String? _errorDetail;
  bool _showChecked = true;
  // Items with an in-flight check/uncheck request — prevents double-tap races
  final _pendingItemIds = <String>{};

  // Stream subscriptions
  StreamSubscription? _itemAddedSub;
  StreamSubscription? _itemUpdatedSub;
  StreamSubscription? _itemRemovedSub;
  StreamSubscription? _presenceSub;
  StreamSubscription? _syncSub;

  final _addItemController = TextEditingController();
  final _addQtyController = TextEditingController();
  final _addUnitController = TextEditingController();
  final _addItemFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    _setupSubscriptions();
    _loadList();
  }

  void _setupSubscriptions() {
    _itemAddedSub = _service.onItemAdded.listen(_handleItemAdded);
    _itemUpdatedSub = _service.onItemUpdated.listen(_handleItemUpdated);
    _itemRemovedSub = _service.onItemRemoved.listen(_handleItemRemoved);
    _presenceSub = _service.onPresenceUpdate.listen(_handlePresenceUpdate);
    _syncSub = _service.onSync.listen(_handleSync);
  }

  Future<void> _loadList() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final list = await _service.getShoppingList(widget.listId);
      if (mounted) {
        setState(() {
          _list = list;
          _isLoading = false;
        });
        if (!kE2EMode) {
          _service.connectWebSocket(widget.listId);
          _service.updatePresence('shopping');
        }
      }
    } catch (e, st) {
      ErrorReporter.report(
        e,
        st,
        area: 'shopping.cart',
        operation: 'loadList',
        extras: {'list_id': widget.listId},
      );
      if (mounted) {
        setState(() {
          _error = 'Failed to load shopping list';
          _errorDetail = ErrorReporter.detail(e);
          _isLoading = false;
        });
      }
    }
  }

  void _handleItemAdded(ShoppingListItem item) {
    if (_list == null) return;
    // Local add + WS broadcast both route here for the same item. Append
    // only if we haven't already stored it; otherwise treat as an update
    // so the tile reconciles without colliding on Dismissible Key(id).
    setState(() {
      final existingIdx =
          _list!.items.indexWhere((i) => i.id == item.id);
      if (existingIdx >= 0) {
        final items = [..._list!.items];
        items[existingIdx] = item;
        _list = _list!.copyWith(items: items);
      } else {
        _list = _list!.copyWith(items: [..._list!.items, item]);
      }
    });
  }

  void _handleItemUpdated(ShoppingListItem item) {
    if (_list == null) return;
    setState(() {
      final items = _list!.items.map((i) => i.id == item.id ? item : i).toList();
      _list = _list!.copyWith(items: items);
    });
  }

  void _handleItemRemoved(String itemId) {
    if (_list == null) return;
    setState(() {
      final items = _list!.items.where((i) => i.id != itemId).toList();
      _list = _list!.copyWith(items: items);
    });
  }

  void _handlePresenceUpdate(OnlineUser user) {
    setState(() {
      _onlineUsers = [
        ..._onlineUsers.where((u) => u.id != user.id),
        if (user.isOnline) user,
      ];
    });
  }

  void _handleSync(SyncResponse sync) {
    setState(() {
      _onlineUsers = sync.onlineUsers
          .map((id) => OnlineUser(id: id, timestamp: DateTime.now()))
          .toList();
    });
  }

  Future<void> _toggleItemChecked(ShoppingListItem item) async {
    if (_list == null || _pendingItemIds.contains(item.id)) return;
    HapticFeedback.lightImpact();
    _pendingItemIds.add(item.id);
    // Optimistic update — UI responds instantly before server confirms
    final optimistic = item.copyWith(isChecked: !item.isChecked);
    _handleItemUpdated(optimistic);
    try {
      final updated = await _service.toggleItemChecked(_list!.id, item);
      _handleItemUpdated(updated);
      _maybeShowPantryUndoSnackbar(updated);
    } catch (e) {
      // Rollback to original state
      _handleItemUpdated(item);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Failed to update item')),
        );
      }
    } finally {
      _pendingItemIds.remove(item.id);
    }
  }

  /// Shows a "Added to pantry — Undo" snackbar when the backend reports a
  /// pantry auto-add (pantry-3 hook).
  ///
  /// Both halves of this notify the pantry, and they do it differently on
  /// purpose. The **add** happened on the server — this client never saw
  /// the pantry item's payload, only its id — so it emits
  /// [PantryChangedExternally] and lets an open pantry view re-read.
  /// The **undo** is performed by this client through [PantryService],
  /// which emits `PantryItemRemoved` with the id it just deleted.
  ///
  /// Before this, neither direction emitted anything: the add bypassed the
  /// client entirely and the undo called `ApiClient` directly, so an open
  /// pantry list missed the item going in and kept the phantom going out,
  /// self-correcting only on the provider's 10-minute TTL backstop.
  void _maybeShowPantryUndoSnackbar(ShoppingListItem updated) {
    if (!mounted) return;
    final pantryId = updated.pantryId;
    final pantryIngredientId = updated.pantryIngredientId;
    if (pantryId == null || pantryIngredientId == null) return;

    // The server added it; tell any open pantry view to re-read. Cheap by
    // construction: the pantry providers are autoDispose, so with no
    // pantry screen mounted this invalidates nothing and costs no request.
    emitMutation(PantryChangedExternally(
      pantryId: pantryId,
      reason: 'shopping-list check-off auto-add',
    ));

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Added "${updated.name}" to pantry'),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () async {
            try {
              // Through PantryService, not ApiClient: the service emits
              // PantryItemRemoved so an open pantry list drops the row.
              await getIt<PantryService>().deletePantryIngredient(
                pantryId,
                pantryIngredientId,
              );
            } catch (_) {
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Undo failed')),
              );
            }
          },
        ),
      ),
    );
  }

  Future<void> _addItem() async {
    final name = _addItemController.text.trim();
    if (name.isEmpty || _list == null) return;

    final qtyText = _addQtyController.text.trim();
    final unitText = _addUnitController.text.trim();
    final quantity = qtyText.isEmpty ? null : double.tryParse(qtyText);
    final unit = unitText.isEmpty ? null : unitText;

    _addItemController.clear();
    _addQtyController.clear();
    _addUnitController.clear();
    HapticFeedback.mediumImpact();

    try {
      final item = await _service.addItem(
        _list!.id,
        name: name,
        quantity: quantity,
        unit: unit,
      );
      _handleItemAdded(item);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Failed to add item')),
        );
      }
    }
  }

  Future<void> _deleteItem(ShoppingListItem item) async {
    HapticFeedback.mediumImpact();
    try {
      await _service.deleteItem(_list!.id, item.id);
      _handleItemRemoved(item.id);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Failed to delete item')),
        );
      }
    }
  }

  Future<void> _shareList() async {
    if (_list == null) return;
    try {
      final shareService = ShareService();
      await shareService.shareShoppingList(
        listId: _list!.id,
        listName: _list!.name,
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

  @override
  void dispose() {
    _itemAddedSub?.cancel();
    _itemUpdatedSub?.cancel();
    _itemRemovedSub?.cancel();
    _presenceSub?.cancel();
    _syncSub?.cancel();
    _addItemController.dispose();
    _addQtyController.dispose();
    _addUnitController.dispose();
    _addItemFocus.dispose();
    _service.updatePresence('online');
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: _buildAppBar(),
      body: _buildBody(),
    );
  }

  PreferredSizeWidget _buildAppBar() {
    final colorScheme = Theme.of(context).colorScheme;
    return AppBar(
      backgroundColor: colorScheme.surface,
      elevation: 0,
      leading: IconButton(
        icon: const Icon(Icons.arrow_back),
        onPressed: () => context.pop(),
      ),
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _list?.name ?? 'Shopping List',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: colorScheme.onSurface,
            ),
          ),
          if (_list != null)
            Text(
              '${_list!.uncheckedCount} items remaining',
              style: TextStyle(
                fontSize: 12,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
      actions: [
        if (_onlineUsers.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: MemberPresence(
              onlineUsers: _onlineUsers,
              maxVisible: 3,
              avatarSize: 28,
            ),
          ),
        if (_list?.isShared == true || _list != null)
          IconButton(
            icon: const Icon(Icons.share),
            onPressed: _shareList,
            tooltip: 'Share List',
          ),
        PopupMenuButton<String>(
          onSelected: (value) {
            switch (value) {
              case 'clear_checked':
                _clearCheckedItems();
                break;
              case 'toggle_checked':
                setState(() {
                  _showChecked = !_showChecked;
                });
                break;
            }
          },
          itemBuilder: (context) => [
            PopupMenuItem(
              value: 'toggle_checked',
              child: Row(
                children: [
                  Icon(
                    _showChecked ? Icons.visibility_off : Icons.visibility,
                    size: 20,
                  ),
                  const SizedBox(width: 12),
                  Text(_showChecked ? 'Hide Completed' : 'Show Completed'),
                ],
              ),
            ),
            const PopupMenuItem(
              value: 'clear_checked',
              child: Row(
                children: [
                  Icon(Icons.delete_sweep, size: 20),
                  SizedBox(width: 12),
                  Text('Clear Completed'),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  void _clearCheckedItems() {
    if (_list == null) return;
    final checkedItems = _list!.items.where((i) => i.isChecked).toList();
    for (final item in checkedItems) {
      _deleteItem(item);
    }
  }

  Widget _buildBody() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_error != null) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: _loadList,
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }

    return Column(
      children: [
        Expanded(child: _buildItemList()),
        _buildAddItemBar(),
      ],
    );
  }

  Widget _buildItemList() {
    final colorScheme = Theme.of(context).colorScheme;
    final appColors = context.appColors;

    if (_list == null || _list!.items.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.shopping_cart_outlined,
              size: 64,
              color: appColors.textDisabled,
            ),
            const SizedBox(height: 16),
            Text(
              'Your shopping list is empty',
              style: TextStyle(
                fontSize: 16,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Add items below to get started',
              style: TextStyle(
                fontSize: 14,
                color: appColors.textTertiary,
              ),
            ),
          ],
        ),
      );
    }

    final unchecked = _list!.items.where((i) => !i.isChecked).toList();
    final checked = _list!.items.where((i) => i.isChecked).toList();

    // Sort unchecked by urgency then name
    unchecked.sort((a, b) {
      final urgencyCompare =
          a.urgencyLevel.sortPriority.compareTo(b.urgencyLevel.sortPriority);
      if (urgencyCompare != 0) return urgencyCompare;
      return a.name.compareTo(b.name);
    });

    return RefreshIndicator(
      onRefresh: _loadList,
      color: colorScheme.primary,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 100),
        children: [
          // Urgency header if there are urgent items
          if (_list!.hasUrgentItems)
            Container(
              margin: const EdgeInsets.all(12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: appColors.warningLight,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Icon(Icons.schedule, color: appColors.warning),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Some items need to be purchased soon!',
                      style: TextStyle(color: appColors.warning),
                    ),
                  ),
                ],
              ),
            ),

          // Unchecked items
          for (final item in unchecked)
            Dismissible(
              key: Key(item.id),
              direction: DismissDirection.endToStart,
              background: Container(
                alignment: Alignment.centerRight,
                padding: const EdgeInsets.only(right: 16),
                color: colorScheme.error,
                child: Icon(Icons.delete, color: colorScheme.surface),
              ),
              onDismissed: (_) => _deleteItem(item),
              child: ShoppingListItemTile(
                item: item,
                onChecked: (_) => _toggleItemChecked(item),
                onLongPress: () => _showItemOptions(item),
              ),
            ),

          // Checked items section
          if (checked.isNotEmpty && _showChecked) ...[
            ShoppingListSection(
              title: 'COMPLETED',
              itemCount: checked.length,
              trailing: TextButton(
                onPressed: _clearCheckedItems,
                child: const Text(
                  'Clear All',
                  style: TextStyle(fontSize: 12),
                ),
              ),
            ),
            for (final item in checked)
              Dismissible(
                key: Key(item.id),
                direction: DismissDirection.endToStart,
                background: Container(
                  alignment: Alignment.centerRight,
                  padding: const EdgeInsets.only(right: 16),
                  color: colorScheme.error,
                  child: Icon(Icons.delete, color: colorScheme.surface),
                ),
                onDismissed: (_) => _deleteItem(item),
                child: ShoppingListItemTile(
                  item: item,
                  showUrgency: false,
                  onChecked: (_) => _toggleItemChecked(item),
                ),
              ),
          ],
        ],
      ),
    );
  }

  void _showItemOptions(ShoppingListItem item) {
    final colorScheme = Theme.of(context).colorScheme;
    showModalBottomSheet(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.edit),
              title: const Text('Edit Item'),
              onTap: () {
                Navigator.pop(context);
                // TODO: Show edit dialog
              },
            ),
            ListTile(
              leading: Icon(Icons.delete, color: colorScheme.error),
              title: Text('Delete Item',
                  style: TextStyle(color: colorScheme.error)),
              onTap: () {
                Navigator.pop(context);
                _deleteItem(item);
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAddItemBar() {
    final colorScheme = Theme.of(context).colorScheme;
    final appColors = context.appColors;
    return Container(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 12,
        bottom: 12 + MediaQuery.of(context).viewPadding.bottom,
      ),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        boxShadow: [
          BoxShadow(
            color: colorScheme.shadow,
            blurRadius: 8,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            flex: 5,
            child: TextField(
              controller: _addItemController,
              focusNode: _addItemFocus,
              style: TextStyle(color: colorScheme.onSurface),
              decoration: InputDecoration(
                hintText: 'Item',
                hintStyle: TextStyle(color: appColors.textTertiary),
                filled: true,
                fillColor: colorScheme.surfaceContainerHighest,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
              ),
              textInputAction: TextInputAction.next,
              onSubmitted: (_) => _addItem(),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 2,
            child: TextField(
              controller: _addQtyController,
              style: TextStyle(color: colorScheme.onSurface),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                hintText: 'Qty',
                hintStyle: TextStyle(color: appColors.textTertiary),
                filled: true,
                fillColor: colorScheme.surfaceContainerHighest,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 12,
                ),
              ),
              textInputAction: TextInputAction.next,
              onSubmitted: (_) => _addItem(),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 3,
            child: TextField(
              controller: _addUnitController,
              style: TextStyle(color: colorScheme.onSurface),
              decoration: InputDecoration(
                hintText: 'Unit',
                hintStyle: TextStyle(color: appColors.textTertiary),
                filled: true,
                fillColor: colorScheme.surfaceContainerHighest,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 12,
                ),
              ),
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _addItem(),
            ),
          ),
          const SizedBox(width: 8),
          Container(
            decoration: BoxDecoration(
              color: colorScheme.primary,
              borderRadius: BorderRadius.circular(12),
            ),
            child: IconButton(
              onPressed: _addItem,
              icon: const Icon(Icons.add),
              color: colorScheme.surface,
            ),
          ),
        ],
      ),
    );
  }
}
