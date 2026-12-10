import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/order_item_model.dart';
import '../models/order_model.dart';
import '../models/payment_model.dart';
import '../models/product_model.dart';
import '../models/shift_model.dart';
import '../models/stock_movement_model.dart';

class SyncStatusSnapshot {
  final int pendingOrders;
  final int pendingOrderItems;
  final int pendingPayments;
  final int pendingProducts;
  final int pendingStockMovements;
  final int pendingShifts;
  final bool isSyncing;
  final DateTime? lastSyncedAt;
  final String? lastError;

  const SyncStatusSnapshot({
    this.pendingOrders = 0,
    this.pendingOrderItems = 0,
    this.pendingPayments = 0,
    this.pendingProducts = 0,
    this.pendingStockMovements = 0,
    this.pendingShifts = 0,
    this.isSyncing = false,
    this.lastSyncedAt,
    this.lastError,
  });

  int get totalPending =>
      pendingOrders +
      pendingOrderItems +
      pendingPayments +
      pendingProducts +
      pendingStockMovements +
      pendingShifts;

  bool get hasPending => totalPending > 0;
}

/// Persistent offline-first sync cache & queue tracking `is_synced` (`0` = pending,
/// `1` = synced) across the 6 core tables (`orders`, `order_items`, `payments`,
/// `products`, `stock_movements`, `shifts`).
class LocalSyncStore {
  static final LocalSyncStore instance = LocalSyncStore._internal();
  LocalSyncStore._internal();

  static const String _ordersKey = 'cafeku_sync_orders_v1';
  static const String _paymentsKey = 'cafeku_sync_payments_v1';
  static const String _productsKey = 'cafeku_sync_products_v1';
  static const String _deletedProductsKey = 'cafeku_sync_deleted_products_v1';
  static const String _movementsKey = 'cafeku_sync_stock_movements_v1';
  static const String _shiftsKey = 'cafeku_sync_shifts_v1';
  static const String _orderOwnerKey = 'cafeku_customer_order_owner_v1';

  bool _loaded = false;
  bool _isSyncing = false;
  DateTime? _lastSyncedAt;
  String? _lastError;

  final Map<String, OrderModel> _orders = {};
  final Map<String, String> _orderOwnerByOrderId = {};
  final Map<String, String> _orderOwnerEmailByOrderId = {};
  final Map<String, PaymentModel> _payments = {};
  final Map<String, ProductModel> _products = {};
  final Set<String> _pendingDeletedProductIds = {};
  final Map<String, StockMovementModel> _stockMovements = {};
  final Map<String, ShiftRecordModel> _shifts = {};

  final ValueNotifier<SyncStatusSnapshot> statusNotifier =
      ValueNotifier<SyncStatusSnapshot>(const SyncStatusSnapshot());

  bool get _isFlutterTest =>
      !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    if (_isFlutterTest) {
      _emitStatus();
      return;
    }
    try {
      final prefs = await SharedPreferences.getInstance();

      final rawOrders = prefs.getString(_ordersKey);
      if (rawOrders != null && rawOrders.isNotEmpty) {
        final decoded = jsonDecode(rawOrders) as List;
        for (final entry in decoded.whereType<Map>()) {
          final order = OrderModel.fromMap(Map<String, dynamic>.from(entry));
          if (order.id.isNotEmpty) _orders[order.id] = order;
        }
      }

      final rawPayments = prefs.getString(_paymentsKey);
      if (rawPayments != null && rawPayments.isNotEmpty) {
        final decoded = jsonDecode(rawPayments) as List;
        for (final entry in decoded.whereType<Map>()) {
          final pay = PaymentModel.fromMap(Map<String, dynamic>.from(entry));
          if (pay.id.isNotEmpty) _payments[pay.id] = pay;
        }
      }

      final rawProducts = prefs.getString(_productsKey);
      if (rawProducts != null && rawProducts.isNotEmpty) {
        final decoded = jsonDecode(rawProducts) as List;
        for (final entry in decoded.whereType<Map>()) {
          final prod = ProductModel.fromMap(Map<String, dynamic>.from(entry));
          if (prod.id.isNotEmpty) _products[prod.id] = prod;
        }
      }

      final rawDeletedProducts = prefs.getStringList(_deletedProductsKey);
      if (rawDeletedProducts != null) {
        _pendingDeletedProductIds.addAll(rawDeletedProducts);
      }

      final rawMovements = prefs.getString(_movementsKey);
      if (rawMovements != null && rawMovements.isNotEmpty) {
        final decoded = jsonDecode(rawMovements) as List;
        for (final entry in decoded.whereType<Map>()) {
          final mov = StockMovementModel.fromMap(
            Map<String, dynamic>.from(entry),
          );
          if (mov.id.isNotEmpty) _stockMovements[mov.id] = mov;
        }
      }

      final rawShifts = prefs.getString(_shiftsKey);
      if (rawShifts != null && rawShifts.isNotEmpty) {
        final decoded = jsonDecode(rawShifts) as List;
        for (final entry in decoded.whereType<Map>()) {
          final shift = ShiftRecordModel.fromMap(
            Map<String, dynamic>.from(entry),
          );
          if (shift.id.isNotEmpty) _shifts[shift.id] = shift;
        }
      }

      final rawOwners = prefs.getString(_orderOwnerKey);
      if (rawOwners != null && rawOwners.isNotEmpty) {
        final decoded = jsonDecode(rawOwners) as Map<String, dynamic>;
        final byId = decoded['by_id'];
        if (byId is Map) {
          for (final entry in byId.entries) {
            final oid = entry.key.toString();
            final owner = entry.value?.toString() ?? '';
            if (oid.isNotEmpty && owner.isNotEmpty) {
              _orderOwnerByOrderId[oid] = owner;
            }
          }
        }
        final byEmail = decoded['by_email'];
        if (byEmail is Map) {
          for (final entry in byEmail.entries) {
            final oid = entry.key.toString();
            final email = entry.value?.toString() ?? '';
            if (oid.isNotEmpty && email.isNotEmpty) {
              _orderOwnerEmailByOrderId[oid] = email;
            }
          }
        }
      }
    } catch (e) {
      debugPrint('Notice: LocalSyncStore load error: $e');
    }
    _emitStatus();
  }

  Future<void> _persistKey(String key, String encoded) async {
    if (_isFlutterTest) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, encoded);
    } catch (_) {}
  }

  Future<void> _persistDeletedProducts() async {
    if (_isFlutterTest) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        _deletedProductsKey,
        _pendingDeletedProductIds.toList(),
      );
    } catch (_) {}
  }

  Future<void> _persistOrders() => _persistKey(
    _ordersKey,
    jsonEncode(_orders.values.map((o) => o.toLocalMap()).toList()),
  );

  Future<void> _persistPayments() => _persistKey(
    _paymentsKey,
    jsonEncode(_payments.values.map((p) => p.toLocalMap()).toList()),
  );

  Future<void> _persistProducts() => _persistKey(
    _productsKey,
    jsonEncode(_products.values.map((p) => p.toLocalMap()).toList()),
  );

  Future<void> _persistMovements() => _persistKey(
    _movementsKey,
    jsonEncode(_stockMovements.values.map((m) => m.toLocalMap()).toList()),
  );

  Future<void> _persistShifts() => _persistKey(
    _shiftsKey,
    jsonEncode(_shifts.values.map((s) => s.toLocalMap()).toList()),
  );

  Future<void> _persistOrderOwners() => _persistKey(
    _orderOwnerKey,
    jsonEncode({
      'by_id': _orderOwnerByOrderId,
      'by_email': _orderOwnerEmailByOrderId,
    }),
  );

  void _emitStatus() {
    final pendingOrderItemsCount = _orders.values.fold<int>(
      0,
      (sum, o) => sum + o.items.where((i) => i.isSynced == 0).length,
    );
    statusNotifier.value = SyncStatusSnapshot(
      pendingOrders: _orders.values.where((o) => o.isSynced == 0).length,
      pendingOrderItems: pendingOrderItemsCount,
      pendingPayments: _payments.values.where((p) => p.isSynced == 0).length,
      pendingProducts:
          _products.values.where((p) => p.isSynced == 0).length +
          _pendingDeletedProductIds.length,
      pendingStockMovements: _stockMovements.values
          .where((m) => m.isSynced == 0)
          .length,
      pendingShifts: _shifts.values.where((s) => s.isSynced == 0).length,
      isSyncing: _isSyncing,
      lastSyncedAt: _lastSyncedAt,
      lastError: _lastError,
    );
  }

  void setSyncState({
    required bool isSyncing,
    DateTime? lastSyncedAt,
    String? lastError,
    bool clearError = false,
  }) {
    _isSyncing = isSyncing;
    if (lastSyncedAt != null) _lastSyncedAt = lastSyncedAt;
    if (clearError) {
      _lastError = null;
    } else if (lastError != null) {
      _lastError = lastError;
    }
    _emitStatus();
  }

  // -------------------------------------------------------------------------
  // READ GETTERS (sorted newest first where relevant)
  // -------------------------------------------------------------------------

  static List<OrderItemModel> sortOrderItems(List<OrderItemModel> items) {
    final sorted = List<OrderItemModel>.from(items);
    sorted.sort((a, b) {
      final nameCmp = a.productName.toLowerCase().compareTo(
        b.productName.toLowerCase(),
      );
      if (nameCmp != 0) return nameCmp;
      final notesCmp = (a.notes ?? '').toLowerCase().compareTo(
        (b.notes ?? '').toLowerCase(),
      );
      return notesCmp != 0 ? notesCmp : a.id.compareTo(b.id);
    });
    return sorted;
  }

  List<ProductModel> getCachedProducts() {
    final list = _products.values.toList()
      ..sort((a, b) {
        final nameCmp = a.name.toLowerCase().compareTo(b.name.toLowerCase());
        return nameCmp != 0 ? nameCmp : a.id.compareTo(b.id);
      });
    return list;
  }

  ProductModel? getProductById(String productId) => _products[productId];

  List<ProductModel> getUnsyncedProducts() =>
      _products.values.where((p) => p.isSynced == 0).toList();

  Set<String> getPendingDeletedProductIds() =>
      Set.unmodifiable(_pendingDeletedProductIds);

  List<OrderModel> getCachedOrders() {
    final list = _orders.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  OrderModel? getOrderById(String orderId) => _orders[orderId];

  Future<void> linkOrderOwner(
    String orderId, {
    String? customerId,
    String? email,
  }) async {
    await ensureLoaded();
    bool changed = false;
    final cleanId = customerId?.trim();
    if (cleanId != null && cleanId.isNotEmpty) {
      if (_orderOwnerByOrderId[orderId] != cleanId) {
        _orderOwnerByOrderId[orderId] = cleanId;
        changed = true;
      }
    }
    final cleanEmail = email?.trim().toLowerCase();
    if (cleanEmail != null &&
        cleanEmail.isNotEmpty &&
        cleanEmail != 'guest@coffi.com') {
      if (_orderOwnerEmailByOrderId[orderId] != cleanEmail) {
        _orderOwnerEmailByOrderId[orderId] = cleanEmail;
        changed = true;
      }
    }
    if (changed) {
      await _persistOrderOwners();
    }
  }

  bool isOrderOwnedBy(String orderId, {String? customerId, String? email}) {
    final cleanId = customerId?.trim();
    if (cleanId != null &&
        cleanId.isNotEmpty &&
        _orderOwnerByOrderId[orderId] == cleanId) {
      return true;
    }
    final cleanEmail = email?.trim().toLowerCase();
    if (cleanEmail != null &&
        cleanEmail.isNotEmpty &&
        cleanEmail != 'guest@coffi.com' &&
        _orderOwnerEmailByOrderId[orderId] == cleanEmail) {
      return true;
    }
    return false;
  }

  List<OrderModel> getUnsyncedOrders() =>
      _orders.values.where((o) => o.isSynced == 0).toList();

  List<OrderItemModel> getUnsyncedOrderItems() {
    final dirty = <OrderItemModel>[];
    for (final order in _orders.values) {
      for (final item in order.items) {
        if (item.isSynced == 0 && order.isSynced == 1) {
          dirty.add(item);
        }
      }
    }
    return dirty;
  }

  List<PaymentModel> getUnsyncedPayments() =>
      _payments.values.where((p) => p.isSynced == 0).toList();

  PaymentModel? getPaymentForOrder(String orderId) {
    for (final p in _payments.values) {
      if (p.orderId == orderId) return p;
    }
    return null;
  }

  List<StockMovementModel> getCachedStockMovements() {
    final list = _stockMovements.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  List<StockMovementModel> getUnsyncedStockMovements() =>
      _stockMovements.values.where((m) => m.isSynced == 0).toList();

  List<ShiftRecordModel> getCachedShifts() {
    final list = _shifts.values.toList()
      ..sort((a, b) => b.openedAt.compareTo(a.openedAt));
    return list;
  }

  List<ShiftRecordModel> getUnsyncedShifts() =>
      _shifts.values.where((s) => s.isSynced == 0).toList();

  // -------------------------------------------------------------------------
  // LOCAL WRITE OPERATIONS (always mark is_synced = 0 unless explicitly synced)
  // -------------------------------------------------------------------------

  Future<void> upsertProduct(ProductModel product, {int isSynced = 0}) async {
    await ensureLoaded();
    _pendingDeletedProductIds.remove(product.id);
    _products[product.id] = product.copyWith(
      isSynced: isSynced,
      updatedAt: product.updatedAt ?? DateTime.now(),
    );
    _emitStatus();
    await _persistProducts();
    await _persistDeletedProducts();
  }

  Future<void> markProductSynced(String productId) async {
    final existing = _products[productId];
    if (existing == null || existing.isSynced == 1) return;
    _products[productId] = existing.copyWith(isSynced: 1);
    _emitStatus();
    await _persistProducts();
  }

  Future<void> queueDeleteProduct(String productId) async {
    await ensureLoaded();
    _products.remove(productId);
    _pendingDeletedProductIds.add(productId);
    _emitStatus();
    await _persistProducts();
    await _persistDeletedProducts();
  }

  Future<void> markProductDeleteSynced(String productId) async {
    if (_pendingDeletedProductIds.remove(productId)) {
      _emitStatus();
      await _persistDeletedProducts();
    }
  }

  Future<void> upsertOrder(
    OrderModel order, {
    int isSynced = 0,
    bool preserveItemSyncFlags = false,
  }) async {
    await ensureLoaded();
    final updatedItems = sortOrderItems(
      order.items
          .map(
            (i) => i.copyWith(
              isSynced: preserveItemSyncFlags ? i.isSynced : isSynced,
            ),
          )
          .toList(),
    );
    _orders[order.id] = order.copyWith(
      items: updatedItems,
      isSynced: isSynced,
      updatedAt: order.updatedAt ?? DateTime.now(),
    );
    final cid = order.customerId?.trim();
    if (cid != null &&
        cid.isNotEmpty &&
        _orderOwnerByOrderId[order.id] != cid) {
      _orderOwnerByOrderId[order.id] = cid;
      await _persistOrderOwners();
    }
    _emitStatus();
    await _persistOrders();
  }

  /// Updates a single order item's `isCompleted` state while preserving its
  /// per-item `isSynced` flag (so `mergeRemoteOrders` never reverts an in-flight
  /// Dapur checklist toggle before Supabase commits).
  Future<bool> updateOrderItemCompleted(
    String orderId,
    String itemId,
    bool isCompleted, {
    int isSynced = 0,
    bool onlyIfClean = false,
  }) async {
    await ensureLoaded();
    final order = _orders[orderId];
    if (order == null) return false;
    final itemIdx = order.items.indexWhere((i) => i.id == itemId);
    if (itemIdx == -1) return false;
    final currentItem = order.items[itemIdx];
    if (onlyIfClean && currentItem.isSynced == 0) {
      return false;
    }
    if (currentItem.isCompleted == isCompleted &&
        currentItem.isSynced == isSynced) {
      return false;
    }
    final updatedItems = List<OrderItemModel>.from(order.items);
    updatedItems[itemIdx] = currentItem.copyWith(
      isCompleted: isCompleted,
      isSynced: isSynced,
    );
    _orders[orderId] = order.copyWith(items: sortOrderItems(updatedItems));
    _emitStatus();
    await _persistOrders();
    return true;
  }

  /// Marks every item in [orderId] as completed while keeping per-item `isSynced`.
  Future<bool> markAllOrderItemsCompletedLocal(
    String orderId, {
    int isSynced = 0,
  }) async {
    await ensureLoaded();
    final order = _orders[orderId];
    if (order == null) return false;
    final updatedItems = sortOrderItems(
      order.items
          .map((i) => i.copyWith(isCompleted: true, isSynced: isSynced))
          .toList(),
    );
    _orders[orderId] = order.copyWith(items: updatedItems);
    _emitStatus();
    await _persistOrders();
    return true;
  }

  Future<void> upsertPayment(PaymentModel payment, {int isSynced = 0}) async {
    await ensureLoaded();
    _payments[payment.id] = payment.copyWith(isSynced: isSynced);
    _emitStatus();
    await _persistPayments();
  }

  Future<void> markOrderAndChildrenSynced(String orderId) async {
    final existing = _orders[orderId];
    if (existing != null) {
      _orders[orderId] = existing.copyWith(
        isSynced: 1,
        items: existing.items.map((i) => i.copyWith(isSynced: 1)).toList(),
      );
      await _persistOrders();
    }
    bool changedPay = false;
    for (final entry in _payments.entries.toList()) {
      if (entry.value.orderId == orderId && entry.value.isSynced == 0) {
        _payments[entry.key] = entry.value.copyWith(isSynced: 1);
        changedPay = true;
      }
    }
    if (changedPay) await _persistPayments();
    _emitStatus();
  }

  Future<void> markOrderItemSynced(String orderId, String itemId) async {
    final order = _orders[orderId];
    if (order == null) return;
    final updatedItems = order.items
        .map((i) => i.id == itemId ? i.copyWith(isSynced: 1) : i)
        .toList();
    _orders[orderId] = order.copyWith(items: updatedItems);
    _emitStatus();
    await _persistOrders();
  }

  Future<void> markPaymentSynced(String paymentId) async {
    final existing = _payments[paymentId];
    if (existing == null || existing.isSynced == 1) return;
    _payments[paymentId] = existing.copyWith(isSynced: 1);
    _emitStatus();
    await _persistPayments();
  }

  Future<void> upsertStockMovement(
    StockMovementModel movement, {
    int isSynced = 0,
  }) async {
    await ensureLoaded();
    _stockMovements[movement.id] = movement.copyWith(isSynced: isSynced);
    _emitStatus();
    await _persistMovements();
  }

  Future<void> markStockMovementSynced(String movementId) async {
    final existing = _stockMovements[movementId];
    if (existing == null || existing.isSynced == 1) return;
    _stockMovements[movementId] = existing.copyWith(isSynced: 1);
    _emitStatus();
    await _persistMovements();
  }

  Future<void> replaceStockMovementWithRemote({
    required String localId,
    required StockMovementModel remote,
  }) async {
    _stockMovements.remove(localId);
    _stockMovements[remote.id] = remote.copyWith(isSynced: 1);
    _emitStatus();
    await _persistMovements();
  }

  Future<void> upsertShift(ShiftRecordModel shift, {int isSynced = 0}) async {
    await ensureLoaded();
    _shifts[shift.id] = shift.copyWith(
      isSynced: isSynced,
      updatedAt: DateTime.now(),
    );
    _emitStatus();
    await _persistShifts();
  }

  Future<void> markShiftSynced(String shiftId) async {
    final existing = _shifts[shiftId];
    if (existing == null || existing.isSynced == 1) return;
    _shifts[shiftId] = existing.copyWith(isSynced: 1);
    _emitStatus();
    await _persistShifts();
  }

  // -------------------------------------------------------------------------
  // SAFE PULL MERGE (NEVER overwrites local records with is_synced == 0)
  // -------------------------------------------------------------------------

  Future<List<ProductModel>> mergeRemoteProducts(
    List<ProductModel> remoteProducts,
  ) async {
    await ensureLoaded();
    final dirtyProducts = <String, ProductModel>{
      for (final p in _products.values)
        if (p.isSynced == 0) p.id: p,
    };

    final merged = <String, ProductModel>{};
    for (final r in remoteProducts) {
      if (_pendingDeletedProductIds.contains(r.id)) continue;
      if (dirtyProducts.containsKey(r.id)) {
        merged[r.id] = dirtyProducts[r.id]!;
      } else {
        merged[r.id] = r.copyWith(isSynced: 1);
      }
    }
    // Keep unsynced newly created products not yet on remote
    for (final entry in dirtyProducts.entries) {
      merged.putIfAbsent(entry.key, () => entry.value);
    }

    _products
      ..clear()
      ..addAll(merged);
    _emitStatus();
    await _persistProducts();
    return getCachedProducts();
  }

  ({bool paymentsRemoved, bool ownersRemoved}) _pruneDeletedOrderChildren(
    Set<String> deletedOrderIds,
  ) {
    bool paymentsRemoved = false;
    final paymentKeysToRemove = _payments.entries
        .where(
          (entry) =>
              deletedOrderIds.contains(entry.value.orderId) ||
              (entry.value.isSynced == 1 &&
                  !_orders.containsKey(entry.value.orderId)),
        )
        .map((entry) => entry.key)
        .toList();
    for (final key in paymentKeysToRemove) {
      _payments.remove(key);
      paymentsRemoved = true;
    }

    bool ownersRemoved = false;
    for (final deletedId in deletedOrderIds) {
      if (_orderOwnerByOrderId.remove(deletedId) != null) {
        ownersRemoved = true;
      }
      if (_orderOwnerEmailByOrderId.remove(deletedId) != null) {
        ownersRemoved = true;
      }
    }

    return (paymentsRemoved: paymentsRemoved, ownersRemoved: ownersRemoved);
  }

  /// Removes a single synced (`is_synced == 1`) order and its local child items/payments
  /// when a cloud delete event arrives; never removes unsynced (`is_synced == 0`) orders.
  Future<bool> deleteSyncedOrderById(String orderId) async {
    await ensureLoaded();
    final cleanId = orderId.trim();
    if (cleanId.isEmpty) return false;
    final existing = _orders[cleanId];
    if (existing == null || existing.isSynced == 0) return false;

    _orders.remove(cleanId);
    final pruned = _pruneDeletedOrderChildren({cleanId});
    _emitStatus();
    await _persistOrders();
    if (pruned.paymentsRemoved) {
      await _persistPayments();
    }
    if (pruned.ownersRemoved) {
      await _persistOrderOwners();
    }
    return true;
  }

  /// Removes a single synced (`is_synced == 1`) `order_item` when a cloud delete event arrives.
  Future<bool> deleteSyncedOrderItemById(
    String itemId, {
    String? orderId,
  }) async {
    await ensureLoaded();
    final cleanItemId = itemId.trim();
    if (cleanItemId.isEmpty) return false;

    bool changed = false;
    final targetIds = (orderId != null && orderId.trim().isNotEmpty)
        ? [orderId.trim()]
        : _orders.keys.toList();

    for (final oid in targetIds) {
      final order = _orders[oid];
      if (order == null || order.isSynced == 0) continue;
      final remaining = order.items
          .where((item) => !(item.id == cleanItemId && item.isSynced == 1))
          .toList();
      if (remaining.length != order.items.length) {
        _orders[oid] = order.copyWith(items: remaining);
        changed = true;
      }
    }

    if (changed) {
      _emitStatus();
      await _persistOrders();
    }
    return changed;
  }

  Future<List<OrderModel>> mergeRemoteOrders(
    List<OrderModel> remoteOrders,
  ) async {
    await ensureLoaded();
    final cloudIds = remoteOrders
        .map((r) => r.id.trim())
        .where((id) => id.isNotEmpty)
        .toSet();

    // 1. Delete local orders that were already synced (is_synced == 1)
    //    and no longer exist in the latest Supabase cloudIds response.
    final deletedOrderIds = <String>{};
    _orders.removeWhere((id, localOrder) {
      final shouldDelete = localOrder.isSynced == 1 && !cloudIds.contains(id);
      if (shouldDelete) {
        deletedOrderIds.add(id);
      }
      return shouldDelete;
    });

    final dirtyOrders = <String, OrderModel>{
      for (final o in _orders.values)
        if (o.isSynced == 0) o.id: o,
    };
    final dirtyItemsByOrder = <String, Map<String, OrderItemModel>>{};
    for (final o in _orders.values) {
      final dirty = {
        for (final i in o.items)
          if (i.isSynced == 0 && !deletedOrderIds.contains(i.orderId)) i.id: i,
      };
      if (dirty.isNotEmpty) {
        dirtyItemsByOrder[o.id] = dirty;
      }
    }

    final merged = <String, OrderModel>{};
    bool ownersChanged = false;
    for (final r in remoteOrders) {
      if (r.id.trim().isEmpty) continue;
      final remoteCid = r.customerId?.trim();
      final preservedCustomerId = (remoteCid != null && remoteCid.isNotEmpty)
          ? remoteCid
          : (_orders[r.id]?.customerId ?? _orderOwnerByOrderId[r.id]);
      if (preservedCustomerId != null &&
          preservedCustomerId.isNotEmpty &&
          _orderOwnerByOrderId[r.id] != preservedCustomerId) {
        _orderOwnerByOrderId[r.id] = preservedCustomerId;
        ownersChanged = true;
      }

      if (dirtyOrders.containsKey(r.id)) {
        final dirty = dirtyOrders[r.id]!;
        merged[r.id] =
            (dirty.customerId == null || dirty.customerId!.isEmpty) &&
                preservedCustomerId != null
            ? dirty.copyWith(customerId: preservedCustomerId)
            : dirty;
        continue;
      }
      final existingLocal = _orders[r.id];
      final existingItemsById = {
        for (final li in (existingLocal?.items ?? const <OrderItemModel>[]))
          li.id: li,
      };
      final dirtyItems = dirtyItemsByOrder[r.id];
      final resolvedItems = sortOrderItems(
        r.items.isNotEmpty
            ? r.items.map((remoteItem) {
                if (dirtyItems != null && dirtyItems.containsKey(remoteItem.id)) {
                  return dirtyItems[remoteItem.id]!;
                }
                final localMatch = existingItemsById[remoteItem.id];
                final hasGenericName =
                    remoteItem.productName.trim().isEmpty ||
                    remoteItem.productName.trim().toLowerCase() == 'item';
                final resolvedName =
                    (hasGenericName &&
                        localMatch != null &&
                        localMatch.productName.trim().isNotEmpty &&
                        localMatch.productName.trim().toLowerCase() != 'item')
                    ? localMatch.productName
                    : remoteItem.productName;
                return remoteItem.copyWith(
                  productName: resolvedName,
                  isSynced: 1,
                );
              }).toList()
            : (existingLocal?.items
                      .where(
                        (i) =>
                            !deletedOrderIds.contains(i.orderId) &&
                            (i.orderId.isEmpty || i.orderId == r.id),
                      )
                      .toList() ??
                  const <OrderItemModel>[]),
      );
      final localPay = getPaymentForOrder(r.id);
      merged[r.id] = r.copyWith(
        customerId: preservedCustomerId,
        items: resolvedItems,
        paymentMethod: (localPay != null && localPay.isSynced == 0)
            ? localPay.paymentMethod
            : r.paymentMethod,
        isSynced: 1,
      );
    }
    for (final entry in dirtyOrders.entries) {
      merged.putIfAbsent(entry.key, () => entry.value);
    }

    _orders
      ..clear()
      ..addAll(merged);

    // 2. Delete orphaned local order_items, payments & owner mappings for deleted orders
    final pruned = _pruneDeletedOrderChildren(deletedOrderIds);
    if (ownersChanged || pruned.ownersRemoved) {
      await _persistOrderOwners();
    }
    if (pruned.paymentsRemoved) {
      await _persistPayments();
    }
    _emitStatus();
    await _persistOrders();

    // 3. Re-read current local orders after cleanup
    return getCachedOrders();
  }

  Future<List<StockMovementModel>> mergeRemoteStockMovements(
    List<StockMovementModel> remoteMovements,
  ) async {
    await ensureLoaded();
    final dirtyMovements = _stockMovements.values
        .where((m) => m.isSynced == 0)
        .toList();

    final merged = <String, StockMovementModel>{};
    for (final r in remoteMovements) {
      merged[r.id] = r.copyWith(isSynced: 1);
    }

    // Re-attach dirty local movements, deduplicating if trigger already wrote equivalent remote row
    for (final dirty in dirtyMovements) {
      if (merged.containsKey(dirty.id)) {
        // Prefer dirty local copy so pending edits are preserved
        merged[dirty.id] = dirty;
        continue;
      }
      final hasMatchingRemoteTriggerRow =
          dirty.referenceId != null &&
          dirty.referenceId!.isNotEmpty &&
          remoteMovements.any(
            (r) =>
                r.referenceId == dirty.referenceId &&
                r.productId == dirty.productId &&
                r.type == dirty.type,
          );
      if (!hasMatchingRemoteTriggerRow) {
        merged[dirty.id] = dirty;
      }
    }

    _stockMovements
      ..clear()
      ..addAll(merged);
    _emitStatus();
    await _persistMovements();
    return getCachedStockMovements();
  }

  Future<List<ShiftRecordModel>> mergeRemoteShifts(
    List<ShiftRecordModel> remoteShifts,
  ) async {
    await ensureLoaded();
    final dirtyShifts = <String, ShiftRecordModel>{
      for (final s in _shifts.values)
        if (s.isSynced == 0) s.id: s,
    };

    final merged = <String, ShiftRecordModel>{};
    for (final r in remoteShifts) {
      if (dirtyShifts.containsKey(r.id)) {
        merged[r.id] = dirtyShifts[r.id]!;
      } else {
        merged[r.id] = r.copyWith(isSynced: 1);
      }
    }
    for (final entry in dirtyShifts.entries) {
      merged.putIfAbsent(entry.key, () => entry.value);
    }

    _shifts
      ..clear()
      ..addAll(merged);
    _emitStatus();
    await _persistShifts();
    return getCachedShifts();
  }

  @visibleForTesting
  void resetForTest() {
    _loaded = true;
    _isSyncing = false;
    _lastSyncedAt = null;
    _lastError = null;
    _orders.clear();
    _payments.clear();
    _products.clear();
    _pendingDeletedProductIds.clear();
    _stockMovements.clear();
    _shifts.clear();
    _orderOwnerByOrderId.clear();
    _orderOwnerEmailByOrderId.clear();
    _emitStatus();
  }
}
