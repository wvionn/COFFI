import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../core/constants/order_status.dart';
import '../core/constants/supabase_config.dart';
import '../models/category_model.dart';
import '../models/order_item_model.dart';
import '../models/order_model.dart';
import '../models/payment_model.dart';
import '../models/product_model.dart';
import '../models/shift_model.dart';
import '../models/stock_movement_model.dart';
import '../models/table_model.dart';
import 'auth_service.dart';
import 'local_sync_store.dart';
import 'store_settings_service.dart';

class SupabaseService {
  static final SupabaseService instance = SupabaseService._internal();
  SupabaseService._internal();

  SupabaseClient? _client;
  bool _isInitialized = false;
  bool _isSyncInProgress = false;
  bool _shiftsTableAvailable = true;
  String? _lastOrderError;
  Timer? _autoSyncTimer;
  final LocalSyncStore _syncStore = LocalSyncStore.instance;

  String? get lastOrderError => _lastOrderError;

  // Stream controllers for Realtime updates
  final _ordersStreamController =
      StreamController<List<OrderModel>>.broadcast();
  final _tablesStreamController =
      StreamController<List<TableModel>>.broadcast();
  final _productsStreamController =
      StreamController<List<ProductModel>>.broadcast();
  final _stockMovementsStreamController =
      StreamController<List<StockMovementModel>>.broadcast();
  final _shiftsStreamController =
      StreamController<List<ShiftRecordModel>>.broadcast();
  final _newOrderAlertController = StreamController<OrderModel>.broadcast();

  Stream<List<OrderModel>> get ordersStream => _ordersStreamController.stream;
  Stream<List<TableModel>> get tablesStream => _tablesStreamController.stream;
  Stream<List<ProductModel>> get productsStream =>
      _productsStreamController.stream;
  Stream<List<StockMovementModel>> get stockMovementsStream =>
      _stockMovementsStreamController.stream;
  Stream<List<ShiftRecordModel>> get shiftsStream =>
      _shiftsStreamController.stream;
  Stream<OrderModel> get newOrderAlertStream => _newOrderAlertController.stream;
  ValueListenable<SyncStatusSnapshot> get syncStatusListenable =>
      _syncStore.statusNotifier;

  // In-memory demo data store (Active fallback and cache)
  final List<CategoryModel> _demoCategories = [];
  final List<TableModel> _demoTables = [];
  final List<ProductModel> _demoProducts = [];
  final List<OrderModel> _demoOrders = [];
  final List<OrderModel> _localFallbackOrders = [];
  final List<StockMovementModel> _demoStockMovements = [];
  final Map<String, String> _actorNameCache = {};
  static const String _barcodeCachePrefsKey = 'cafeku_product_barcodes';
  Map<String, String> _localBarcodeCache = {};
  bool _barcodeCacheLoaded = false;

  bool get _isFlutterTest =>
      !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

  Future<void> _ensureBarcodeCacheLoaded() async {
    if (_barcodeCacheLoaded) return;
    _barcodeCacheLoaded = true;
    if (_isFlutterTest) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_barcodeCachePrefsKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        _localBarcodeCache = decoded.map(
          (k, v) => MapEntry(k, v?.toString() ?? ''),
        );
      }
    } catch (_) {}
  }

  Future<void> _persistProductBarcode(String productId, String? barcode) async {
    await _ensureBarcodeCacheLoaded();
    final trimmed = barcode?.trim() ?? '';
    if (trimmed.isEmpty) {
      _localBarcodeCache.remove(productId);
    } else {
      _localBarcodeCache[productId] = trimmed;
    }
    if (_isFlutterTest) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _barcodeCachePrefsKey,
        jsonEncode(_localBarcodeCache),
      );
    } catch (_) {}
  }

  List<ProductModel> _mergeCachedBarcodes(List<ProductModel> products) {
    return products.map((p) {
      if ((p.barcode == null || p.barcode!.trim().isEmpty) &&
          (_localBarcodeCache[p.id]?.isNotEmpty ?? false)) {
        return p.copyWith(barcode: _localBarcodeCache[p.id]);
      }
      return p;
    }).toList();
  }

  bool get isConnected =>
      _isInitialized && _client != null && SupabaseConfig.isConfigured();

  bool _isValidUuid(dynamic str) {
    if (str == null || str is! String) return false;
    final uuidRegex = RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
    );
    return uuidRegex.hasMatch(str);
  }

  SupabaseClient get client {
    if (_client == null) {
      throw StateError('Supabase client not initialized yet.');
    }
    return _client!;
  }

  /// Initialize Supabase, persistent offline sync store & realtime channels.
  Future<void> initialize() async {
    await _syncStore.ensureLoaded();
    _initDemoData();
    _seedActorNamesFromDemo();

    // In widget tests, avoid platform channels, timers & network requests
    if (_isFlutterTest) {
      debugPrint('Test environment detected. Operating in Demo/Fallback mode.');
      return;
    }

    if (SupabaseConfig.isConfigured()) {
      try {
        if (_client == null) {
          try {
            _client = Supabase.instance.client;
          } catch (_) {
            await Supabase.initialize(
              url: SupabaseConfig.supabaseUrl,
              anonKey: SupabaseConfig.supabaseAnonKey,
            );
            _client = Supabase.instance.client;
          }
        }
        _isInitialized = true;
        _setupRealtimeSubscriptions();
        _startAutoSyncTimer();
        unawaited(StoreSettingsService.instance.load());
        unawaited(syncPendingData());
        debugPrint(
          'Supabase connected successfully to: ${SupabaseConfig.supabaseUrl}',
        );
      } catch (e) {
        debugPrint(
          'Supabase initialization error: $e. Operating in Demo/Fallback mode.',
        );
      }
    } else {
      debugPrint(
        'Supabase credentials not configured. Operating in Demo/Fallback mode.',
      );
    }
  }

  void _seedActorNamesFromDemo() {
    for (final profile in AuthService.instance.demoStaffList) {
      if (profile.id.isNotEmpty) {
        _actorNameCache[profile.id] = profile.fullName;
      }
    }
    final active = AuthService.instance.currentProfile;
    if (active != null && active.id.isNotEmpty) {
      _actorNameCache[active.id] = active.fullName;
    }
  }

  String? _resolveCurrentActorId([String? explicitId]) {
    if (explicitId != null && explicitId.trim().isNotEmpty) {
      return explicitId.trim();
    }
    return AuthService.instance.currentProfile?.id;
  }

  String _resolveCurrentActorName([String? explicitName, String? actorId]) {
    if (explicitName != null && explicitName.trim().isNotEmpty) {
      return explicitName.trim();
    }
    if (actorId != null && (_actorNameCache[actorId]?.isNotEmpty ?? false)) {
      return _actorNameCache[actorId]!;
    }
    final current = AuthService.instance.currentProfile;
    if (current != null && current.fullName.trim().isNotEmpty) {
      return current.fullName.trim();
    }
    return 'Sistem POS';
  }

  void _startAutoSyncTimer() {
    if (_isFlutterTest) return;
    _autoSyncTimer?.cancel();
    _autoSyncTimer = Timer.periodic(const Duration(seconds: 15), (_) async {
      if (!isConnected) return;
      await syncPendingData();
    });
  }

  void _setupRealtimeSubscriptions() {
    if (_client == null) return;

    try {
      _client!
          .channel('public:orders')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'orders',
            callback: (payload) {
              unawaited(fetchOrders());
              if (payload.eventType == PostgresChangeEvent.insert) {
                final newRecord = payload.newRecord;
                final newOrder = OrderModel.fromMap(newRecord);
                if (!newOrder.isCancelled && !newOrder.isCompleted) {
                  _newOrderAlertController.add(newOrder);
                }
              } else if (payload.eventType == PostgresChangeEvent.update) {
                final oldStatus = OrderStatuses.normalize(
                  payload.oldRecord['status']?.toString(),
                );
                final newOrder = OrderModel.fromMap(payload.newRecord);
                if (oldStatus == OrderStatuses.waitingValidation &&
                    (newOrder.isPending || newOrder.isProcessing)) {
                  _newOrderAlertController.add(newOrder);
                }
              }
            },
          )
          .subscribe((status, [err]) {
            if (status == RealtimeSubscribeStatus.subscribed) {
              unawaited(syncPendingData());
            }
          });

      _client!
          .channel('public:order_items')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'order_items',
            callback: (_) => unawaited(fetchOrders()),
          )
          .subscribe();

      _client!
          .channel('public:payments')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'payments',
            callback: (_) => unawaited(fetchOrders()),
          )
          .subscribe();

      _client!
          .channel('public:cafe_tables')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'cafe_tables',
            callback: (_) => unawaited(fetchTables()),
          )
          .subscribe();

      _client!
          .channel('public:products')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'products',
            callback: (_) => unawaited(fetchProducts()),
          )
          .subscribe();

      _client!
          .channel('public:stock_movements')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'stock_movements',
            callback: (_) => unawaited(fetchStockMovements()),
          )
          .subscribe();

      _client!
          .channel('public:shifts')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'shifts',
            callback: (_) => unawaited(fetchShifts()),
          )
          .subscribe();

      _client!
          .channel('public:store_settings')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'store_settings',
            callback: (payload) {
              if (payload.newRecord.isNotEmpty) {
                StoreSettingsService.instance.applyRemotePayload(
                  payload.newRecord,
                );
              }
            },
          )
          .subscribe();
    } catch (e) {
      debugPrint('Realtime channel subscription error: $e');
    }
  }

  /// Pushes all dirty (`is_synced == 0`) local records across `products`,
  /// `orders`, `order_items`, `payments`, `stock_movements`, and `shifts`
  /// to Supabase and marks them `is_synced = 1` upon success.
  Future<int> syncPendingData() async {
    await _syncStore.ensureLoaded();
    if (_isSyncInProgress || !isConnected) {
      return 0;
    }

    final snapshotBefore = _syncStore.statusNotifier.value;
    if (!snapshotBefore.hasPending) {
      return 0;
    }

    _isSyncInProgress = true;
    _syncStore.setSyncState(isSyncing: true, clearError: true);
    int pushedCount = 0;

    try {
      // 1. Pending product deletes & upserts
      for (final deletedId in _syncStore.getPendingDeletedProductIds()) {
        try {
          if (_isValidUuid(deletedId)) {
            await client.from('products').delete().eq('id', deletedId);
          }
          await _syncStore.markProductDeleteSynced(deletedId);
          pushedCount++;
        } catch (e) {
          debugPrint('Sync deleteProduct failed ($deletedId): $e');
        }
      }

      for (final product in _syncStore.getUnsyncedProducts()) {
        if (!_isValidUuid(product.id)) {
          await _syncStore.markProductSynced(product.id);
          continue;
        }
        try {
          await _upsertProductRemote(product);
          await _syncStore.markProductSynced(product.id);
          pushedCount++;
        } catch (e) {
          debugPrint('Sync product failed (${product.id}): $e');
        }
      }

      // 2. Pending orders (+ order_items & payments)
      for (final order in _syncStore.getUnsyncedOrders()) {
        try {
          final pay = _syncStore.getPaymentForOrder(order.id);
          await _pushOrderToSupabase(order, pay);
          await _syncStore.markOrderAndChildrenSynced(order.id);
          pushedCount++;
        } catch (e) {
          debugPrint('Sync order failed (${order.id}): $e');
        }
      }

      // 3. Pending standalone order_item updates (e.g. Dapur offline checklist)
      for (final item in _syncStore.getUnsyncedOrderItems()) {
        try {
          if (_isValidUuid(item.id)) {
            await client
                .from('order_items')
                .update({'is_completed': item.isCompleted})
                .eq('id', item.id);
          }
          await _syncStore.markOrderItemSynced(item.orderId, item.id);
          pushedCount++;
        } catch (e) {
          debugPrint('Sync order_item failed (${item.id}): $e');
        }
      }

      // 4. Pending standalone payment updates
      for (final payment in _syncStore.getUnsyncedPayments()) {
        if (!_isValidUuid(payment.orderId)) {
          await _syncStore.markPaymentSynced(payment.id);
          continue;
        }
        try {
          await _upsertPaymentRemote(payment);
          await _syncStore.markPaymentSynced(payment.id);
          pushedCount++;
        } catch (e) {
          debugPrint('Sync payment failed (${payment.id}): $e');
        }
      }

      // 5. Pending stock_movements
      for (final movement in _syncStore.getUnsyncedStockMovements()) {
        if (!_isValidUuid(movement.productId)) {
          await _syncStore.markStockMovementSynced(movement.id);
          continue;
        }
        try {
          await _upsertMovementWithDedupRemote(movement);
          await _syncStore.markStockMovementSynced(movement.id);
          pushedCount++;
        } catch (e) {
          debugPrint('Sync stock_movement failed (${movement.id}): $e');
        }
      }

      // 6. Pending shifts
      if (_shiftsTableAvailable) {
        for (final shift in _syncStore.getUnsyncedShifts()) {
          try {
            await client
                .from('shifts')
                .upsert(
                  shift.toMap(validCashierUuid: _isValidUuid(shift.cashierId)),
                );
            await _syncStore.markShiftSynced(shift.id);
            pushedCount++;
          } catch (e) {
            final msg = e.toString().toLowerCase();
            if (msg.contains('does not exist') ||
                msg.contains('could not find the table') ||
                msg.contains('42p01') ||
                msg.contains('pgrst205')) {
              _shiftsTableAvailable = false;
              debugPrint(
                'Notice: shifts table not created yet in Supabase; keeping shift queue locally until migration runs.',
              );
              break;
            }
            debugPrint('Sync shift failed (${shift.id}): $e');
          }
        }
      }

      if (await StoreSettingsService.instance.syncIfPending()) {
        pushedCount++;
      }

      _syncStore.setSyncState(
        isSyncing: false,
        lastSyncedAt: DateTime.now(),
        clearError: true,
      );

      if (pushedCount > 0) {
        await Future.wait([
          fetchProducts(),
          fetchStockMovements(),
          fetchOrders(),
        ]);
      }
      return pushedCount;
    } catch (e) {
      if (await StoreSettingsService.instance.syncIfPending()) {
        pushedCount++;
      }

      _syncStore.setSyncState(isSyncing: false, lastError: e.toString());
      return pushedCount;
    } finally {
      _isSyncInProgress = false;
    }
  }

  // =========================================================================
  // CATEGORIES
  // =========================================================================

  Future<List<CategoryModel>> fetchCategories() async {
    if (isConnected) {
      try {
        final data = await client
            .from('categories')
            .select()
            .order('sort_order', ascending: true);
        final list = (data as List)
            .map((e) => CategoryModel.fromMap(e))
            .toList();
        return list;
      } catch (e) {
        debugPrint('Error fetchCategories: $e');
      }
    }
    return List.from(_demoCategories);
  }

  Future<bool> saveCategory(CategoryModel category) async {
    if (isConnected && _isValidUuid(category.id)) {
      try {
        await client.from('categories').upsert(category.toMap());
        return true;
      } catch (e) {
        debugPrint('Error saveCategory: $e');
      }
    }

    final index = _demoCategories.indexWhere((c) => c.id == category.id);
    if (index != -1) {
      _demoCategories[index] = category;
    } else {
      _demoCategories.add(category);
    }
    return true;
  }

  Future<bool> deleteCategory(String categoryId) async {
    if (isConnected && _isValidUuid(categoryId)) {
      try {
        await client.from('categories').delete().eq('id', categoryId);
        return true;
      } catch (e) {
        debugPrint('Error deleteCategory: $e');
      }
    }

    _demoCategories.removeWhere((c) => c.id == categoryId);
    return true;
  }

  // =========================================================================
  // CAFE TABLES
  // =========================================================================

  Future<List<TableModel>> fetchTables() async {
    if (isConnected) {
      try {
        final data = await client
            .from('cafe_tables')
            .select()
            .order('table_number', ascending: true);
        final list = (data as List).map((e) => TableModel.fromMap(e)).toList();
        _tablesStreamController.add(list);
        return list;
      } catch (e) {
        debugPrint('Error fetchTables: $e');
      }
    }
    _tablesStreamController.add(List.from(_demoTables));
    return List.from(_demoTables);
  }

  Future<bool> addTable({
    required String tableNumber,
    String area = 'Indoor',
    int capacity = 4,
  }) async {
    final newTable = TableModel(
      id: const Uuid().v4(),
      tableNumber: tableNumber,
      area: area,
      capacity: capacity,
      status: 'available',
    );

    if (isConnected) {
      try {
        await client.from('cafe_tables').insert(newTable.toMap());
        await fetchTables();
        return true;
      } catch (e) {
        debugPrint('Error addTable: $e');
      }
    }

    _demoTables.add(newTable);
    _tablesStreamController.add(List.from(_demoTables));
    return true;
  }

  Future<int> autoGenerateTables({
    required String prefix,
    required int startNumber,
    required int endNumber,
    String area = 'Indoor',
    int capacity = 4,
  }) async {
    int count = 0;
    final List<TableModel> batch = [];

    for (int i = startNumber; i <= endNumber; i++) {
      final numStr = i < 10 ? '0$i' : '$i';
      final tableNumber = '$prefix $numStr'.trim();

      // Check if already exists in demo
      if (!_demoTables.any(
        (t) => t.tableNumber.toLowerCase() == tableNumber.toLowerCase(),
      )) {
        final t = TableModel(
          id: const Uuid().v4(),
          tableNumber: tableNumber,
          area: area,
          capacity: capacity,
          status: 'available',
        );
        batch.add(t);
        count++;
      }
    }

    if (isConnected && batch.isNotEmpty) {
      try {
        await client
            .from('cafe_tables')
            .insert(batch.map((e) => e.toMap()).toList());
        await fetchTables();
        return count;
      } catch (e) {
        debugPrint('Error autoGenerateTables: $e');
      }
    }

    _demoTables.addAll(batch);
    _tablesStreamController.add(List.from(_demoTables));
    return count;
  }

  Future<bool> updateTableStatus(
    String tableId,
    String status, {
    String? orderId,
  }) async {
    if (isConnected) {
      try {
        await client
            .from('cafe_tables')
            .update({'status': status, 'current_order_id': orderId})
            .eq('id', tableId);
        await fetchTables();
        return true;
      } catch (e) {
        debugPrint('Error updateTableStatus: $e');
      }
    }

    final index = _demoTables.indexWhere((t) => t.id == tableId);
    if (index != -1) {
      _demoTables[index] = _demoTables[index].copyWith(
        status: status,
        currentOrderId: orderId,
        clearCurrentOrderId: orderId == null,
      );
      _tablesStreamController.add(List.from(_demoTables));
      return true;
    }
    return false;
  }

  Future<bool> forceFreeTable(String tableId) async {
    return updateTableStatus(tableId, 'available', orderId: null);
  }

  // =========================================================================
  // PRODUCTS & MENU
  // =========================================================================

  Future<void> _upsertProductRemote(ProductModel product) async {
    final stdPayload = Map<String, dynamic>.from(
      product.toStandardSupabaseMap(),
    );
    if (!_isValidUuid(stdPayload['category_id'])) {
      stdPayload['category_id'] = null;
    }
    try {
      await client.from('products').upsert(stdPayload);
      return;
    } catch (_) {
      final altPayload = Map<String, dynamic>.from(product.toMap());
      if (!_isValidUuid(altPayload['category_id'])) {
        altPayload['category_id'] = null;
      }
      altPayload['unit'] = product.displayUnit;
      await client.from('products').upsert(altPayload);
    }
  }

  Future<List<ProductModel>> fetchProducts() async {
    await _ensureBarcodeCacheLoaded();
    await _syncStore.ensureLoaded();
    if (isConnected) {
      try {
        final data = await client
            .from('products')
            .select()
            .order('name', ascending: true);
        final remoteList = _mergeCachedBarcodes(
          (data as List)
              .map((e) => ProductModel.fromMap(Map<String, dynamic>.from(e)))
              .toList(),
        );
        final merged = await _syncStore.mergeRemoteProducts(remoteList);
        _demoProducts
          ..clear()
          ..addAll(merged);
        _productsStreamController.add(merged);
        return merged;
      } catch (e) {
        debugPrint('Error fetchProducts: $e');
      }
    }
    final cached = _syncStore.getCachedProducts();
    final baseList = _demoProducts.isNotEmpty
        ? List<ProductModel>.from(_demoProducts)
        : cached;
    final dirtyById = {
      for (final p in _syncStore.getUnsyncedProducts()) p.id: p,
    };
    final deletedIds = _syncStore.getPendingDeletedProductIds();
    final combined = baseList
        .where((p) => !deletedIds.contains(p.id))
        .map((p) => dirtyById[p.id] ?? p)
        .toList();
    for (final d in dirtyById.values) {
      if (!deletedIds.contains(d.id) && !combined.any((p) => p.id == d.id)) {
        combined.add(d);
      }
    }
    final demoList = _mergeCachedBarcodes(combined);
    _productsStreamController.add(demoList);
    return demoList;
  }

  Future<bool> saveProduct(ProductModel product) async {
    await _persistProductBarcode(product.id, product.barcode);
    final dirtyProduct = product.copyWith(
      isSynced: 0,
      updatedAt: DateTime.now(),
    );

    final index = _demoProducts.indexWhere((p) => p.id == dirtyProduct.id);
    if (index != -1) {
      _demoProducts[index] = dirtyProduct;
    } else {
      _demoProducts.add(dirtyProduct);
    }
    await _syncStore.upsertProduct(dirtyProduct, isSynced: 0);
    _productsStreamController.add(
      _mergeCachedBarcodes(List.from(_demoProducts)),
    );

    if (isConnected && _isValidUuid(dirtyProduct.id)) {
      try {
        await _upsertProductRemote(dirtyProduct);
        await _syncStore.markProductSynced(dirtyProduct.id);
        final idx2 = _demoProducts.indexWhere((p) => p.id == dirtyProduct.id);
        if (idx2 != -1) {
          _demoProducts[idx2] = _demoProducts[idx2].copyWith(isSynced: 1);
        }
        await fetchProducts();
        return true;
      } catch (e) {
        debugPrint('Error saveProduct (queued offline is_synced=0): $e');
      }
    }

    return true;
  }

  Future<bool> deleteProduct(String productId) async {
    _demoProducts.removeWhere((p) => p.id == productId);
    await _syncStore.queueDeleteProduct(productId);
    _productsStreamController.add(
      _mergeCachedBarcodes(List.from(_demoProducts)),
    );

    if (isConnected && _isValidUuid(productId)) {
      try {
        await client.from('products').delete().eq('id', productId);
        await _syncStore.markProductDeleteSynced(productId);
        await fetchProducts();
        return true;
      } catch (e) {
        debugPrint('Error deleteProduct (queued offline): $e');
      }
    }

    return true;
  }

  Future<bool> toggleProductSoldOut(String productId, bool isSoldOut) async {
    final index = _demoProducts.indexWhere((p) => p.id == productId);
    if (index != -1) {
      final updated = _demoProducts[index].copyWith(
        isActive: !isSoldOut,
        isSynced: 0,
        updatedAt: DateTime.now(),
      );
      _demoProducts[index] = updated;
      await _syncStore.upsertProduct(updated, isSynced: 0);
      _productsStreamController.add(
        _mergeCachedBarcodes(List.from(_demoProducts)),
      );
    }

    if (isConnected && _isValidUuid(productId)) {
      try {
        await client
            .from('products')
            .update({'is_active': !isSoldOut})
            .eq('id', productId);
        await _syncStore.markProductSynced(productId);
        if (index != -1) {
          _demoProducts[index] = _demoProducts[index].copyWith(isSynced: 1);
        }
        await fetchProducts();
        return true;
      } catch (e) {
        debugPrint('Error toggleProductSoldOut (queued offline): $e');
        return index != -1;
      }
    }

    return index != -1;
  }

  // =========================================================================
  // STOCK MANAGEMENT, MUTATIONS & OPNAME
  // =========================================================================

  Future<void> _upsertMovementPayload(StockMovementModel movement) async {
    final validActor = _isValidUuid(movement.actorId) ? movement.actorId : null;
    final validRef = _isValidUuid(movement.referenceId)
        ? movement.referenceId
        : null;

    final extPayload =
        Map<String, dynamic>.from(movement.toExtendedSupabaseMap())
          ..['actor_id'] = validActor
          ..['created_by'] = validActor
          ..['reference_id'] = validRef
          ..['order_id'] = movement.isOut ? validRef : null;

    try {
      await client.from('stock_movements').upsert(extPayload);
      return;
    } catch (_) {
      final stdPayload = Map<String, dynamic>.from(movement.toMap())
        ..['created_by'] = validActor
        ..['reference_id'] = validRef;
      try {
        await client.from('stock_movements').upsert(stdPayload);
        return;
      } catch (_) {
        final altPayload =
            Map<String, dynamic>.from(movement.toAltSupabaseMap())
              ..['created_by'] = validActor
              ..['reference_id'] = validRef;
        await client.from('stock_movements').upsert(altPayload);
      }
    }
  }

  Future<void> _upsertMovementWithDedupRemote(
    StockMovementModel movement,
  ) async {
    if (movement.isOut &&
        _isValidUuid(movement.referenceId) &&
        _isValidUuid(movement.productId)) {
      try {
        final existing = await client
            .from('stock_movements')
            .select('id, created_by')
            .eq('reference_id', movement.referenceId!)
            .eq('product_id', movement.productId)
            .limit(1);
        if (existing.isNotEmpty) {
          final existingId = existing.first['id']?.toString();
          if (existingId != null &&
              existingId.isNotEmpty &&
              _isValidUuid(movement.actorId) &&
              existing.first['created_by'] == null) {
            try {
              await client
                  .from('stock_movements')
                  .update({'created_by': movement.actorId})
                  .eq('id', existingId);
            } catch (_) {}
          }
          await _syncStore.replaceStockMovementWithRemote(
            localId: movement.id,
            remote: movement.copyWith(
              id: existingId ?? movement.id,
              isSynced: 1,
            ),
          );
          return;
        }
      } catch (_) {}
    }

    await _upsertMovementPayload(movement);
    await _syncStore.markStockMovementSynced(movement.id);
  }

  StockMovementModel _enrichMovementNames(
    StockMovementModel m,
    Map<String, String> productNameById,
  ) {
    var resolvedProduct = m.productName.trim();
    if (resolvedProduct.isEmpty || resolvedProduct.toLowerCase() == 'produk') {
      resolvedProduct = productNameById[m.productId] ?? 'Produk';
    }
    var resolvedActor = m.actorName?.trim();
    if ((resolvedActor == null || resolvedActor.isEmpty) &&
        m.actorId != null &&
        _actorNameCache.containsKey(m.actorId)) {
      resolvedActor = _actorNameCache[m.actorId];
    }
    if (resolvedProduct == m.productName && resolvedActor == m.actorName) {
      return m;
    }
    return m.copyWith(productName: resolvedProduct, actorName: resolvedActor);
  }

  Future<List<StockMovementModel>> fetchStockMovements() async {
    await _syncStore.ensureLoaded();
    _seedActorNamesFromDemo();

    final productNameById = <String, String>{
      for (final p in _demoProducts) p.id: p.name,
    };

    if (isConnected) {
      try {
        try {
          final prodRows = await client.from('products').select('id, name');
          for (final p in (prodRows as List)) {
            final pid = p['id']?.toString();
            final pname = p['name']?.toString();
            if (pid != null && pname != null && pname.isNotEmpty) {
              productNameById[pid] = pname;
            }
          }
        } catch (_) {}

        try {
          final profRows = await client
              .from('profiles')
              .select('id, full_name');
          for (final p in (profRows as List)) {
            final uid = p['id']?.toString();
            final fname = p['full_name']?.toString();
            if (uid != null && fname != null && fname.isNotEmpty) {
              _actorNameCache[uid] = fname;
            }
          }
        } catch (_) {}

        List rawList;
        try {
          final joinedData = await client
              .from('stock_movements')
              .select('*, products(name)')
              .order('created_at', ascending: false)
              .limit(150);
          rawList = joinedData as List;
        } catch (_) {
          final plainData = await client
              .from('stock_movements')
              .select()
              .order('created_at', ascending: false)
              .limit(150);
          rawList = plainData as List;
        }

        final remoteList = rawList
            .map(
              (e) => _enrichMovementNames(
                StockMovementModel.fromMap(Map<String, dynamic>.from(e)),
                productNameById,
              ),
            )
            .toList();

        final merged =
            (await _syncStore.mergeRemoteStockMovements(
                remoteList,
              )).map((m) => _enrichMovementNames(m, productNameById)).toList()
              ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

        _stockMovementsStreamController.add(merged);
        return merged;
      } catch (e) {
        debugPrint('Error fetchStockMovements: $e');
      }
    }

    final map = <String, StockMovementModel>{};
    for (final m in _demoStockMovements) {
      map[m.id] = _enrichMovementNames(m, productNameById);
    }
    for (final m in _syncStore.getUnsyncedStockMovements()) {
      map[m.id] = _enrichMovementNames(m, productNameById);
    }
    final result = map.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    _stockMovementsStreamController.add(result);
    return result;
  }

  Future<bool> restockProduct({
    required String productId,
    required int addQuantity,
    required double buyCost,
    String? notes,
    int? currentStock,
    String? productName,
    String? actorId,
    String? actorName,
  }) async {
    int before = currentStock ?? 0;
    String resolvedName = productName ?? 'Produk';
    final resolvedActorId = _resolveCurrentActorId(actorId);
    final resolvedActorName = _resolveCurrentActorName(
      actorName,
      resolvedActorId,
    );

    final demoIndex = _demoProducts.indexWhere((p) => p.id == productId);
    if (demoIndex != -1) {
      before = currentStock ?? _demoProducts[demoIndex].stock;
      resolvedName = productName ?? _demoProducts[demoIndex].name;
    }

    int after = before + addQuantity;
    var movement = StockMovementModel(
      id: const Uuid().v4(),
      productId: productId,
      productName: resolvedName,
      type: 'in',
      quantity: addQuantity,
      stockBefore: before,
      stockAfter: after,
      notes: (notes != null && notes.trim().isNotEmpty)
          ? notes.trim()
          : 'Restock masuk',
      actorId: resolvedActorId,
      actorName: resolvedActorName,
      createdAt: DateTime.now(),
      isSynced: 0,
    );

    if (demoIndex != -1) {
      final updatedProd = _demoProducts[demoIndex].copyWith(
        stock: after,
        isActive: true,
        isSynced: 0,
        updatedAt: DateTime.now(),
      );
      _demoProducts[demoIndex] = updatedProd;
      await _syncStore.upsertProduct(updatedProd, isSynced: 0);
    }
    _demoStockMovements.insert(0, movement);
    await _syncStore.upsertStockMovement(movement, isSynced: 0);
    _productsStreamController.add(List.from(_demoProducts));
    _stockMovementsStreamController.add(await fetchStockMovementsOfflineSafe());

    if (isConnected && _isValidUuid(productId)) {
      try {
        final existing = await client
            .from('products')
            .select()
            .eq('id', productId)
            .maybeSingle();
        final usesCurrentStockCol =
            existing != null && existing.containsKey('current_stock');
        if (existing != null) {
          before =
              ((existing['stock'] ?? existing['current_stock']) as num?)
                  ?.toInt() ??
              before;
          resolvedName = existing['name']?.toString() ?? resolvedName;
          after = before + addQuantity;
          movement = movement.copyWith(
            productName: resolvedName,
            stockBefore: before,
            stockAfter: after,
          );
          await _syncStore.upsertStockMovement(movement, isSynced: 0);
        }

        await client
            .from('products')
            .update({
              usesCurrentStockCol ? 'current_stock' : 'stock': after,
              'is_active': true,
            })
            .eq('id', productId);
        await _syncStore.markProductSynced(productId);

        try {
          await _upsertMovementPayload(movement);
          await _syncStore.markStockMovementSynced(movement.id);
          final demoMoveIdx = _demoStockMovements.indexWhere(
            (m) => m.id == movement.id,
          );
          if (demoMoveIdx != -1) {
            _demoStockMovements[demoMoveIdx] = movement.copyWith(isSynced: 1);
          }
        } catch (moveErr) {
          debugPrint('Notice: stock_movements insert queued offline: $moveErr');
        }

        await fetchProducts();
        await fetchStockMovements();
        return true;
      } catch (e) {
        debugPrint('Error restockProduct Supabase (queued is_synced=0): $e');
        return demoIndex != -1;
      }
    }

    return demoIndex != -1;
  }

  Future<bool> stockOpname({
    required String productId,
    required int actualPhysicalStock,
    required String reason,
    int? currentStock,
    String? productName,
    String? actorId,
    String? actorName,
  }) async {
    int before = currentStock ?? 0;
    String resolvedName = productName ?? 'Produk';
    final resolvedActorId = _resolveCurrentActorId(actorId);
    final resolvedActorName = _resolveCurrentActorName(
      actorName,
      resolvedActorId,
    );

    final demoIndex = _demoProducts.indexWhere((p) => p.id == productId);
    if (demoIndex != -1) {
      before = currentStock ?? _demoProducts[demoIndex].stock;
      resolvedName = productName ?? _demoProducts[demoIndex].name;
    }

    int diff = actualPhysicalStock - before;
    var movement = StockMovementModel(
      id: const Uuid().v4(),
      productId: productId,
      productName: resolvedName,
      type: 'adjustment',
      quantity: diff,
      stockBefore: before,
      stockAfter: actualPhysicalStock,
      notes: 'Opname: $reason',
      actorId: resolvedActorId,
      actorName: resolvedActorName,
      createdAt: DateTime.now(),
      isSynced: 0,
    );

    if (demoIndex != -1) {
      final updatedProd = _demoProducts[demoIndex].copyWith(
        stock: actualPhysicalStock,
        isActive: actualPhysicalStock > 0,
        isSynced: 0,
        updatedAt: DateTime.now(),
      );
      _demoProducts[demoIndex] = updatedProd;
      await _syncStore.upsertProduct(updatedProd, isSynced: 0);
    }
    _demoStockMovements.insert(0, movement);
    await _syncStore.upsertStockMovement(movement, isSynced: 0);
    _productsStreamController.add(List.from(_demoProducts));
    _stockMovementsStreamController.add(await fetchStockMovementsOfflineSafe());

    if (isConnected && _isValidUuid(productId)) {
      try {
        final existing = await client
            .from('products')
            .select()
            .eq('id', productId)
            .maybeSingle();
        final usesCurrentStockCol =
            existing != null && existing.containsKey('current_stock');
        if (existing != null) {
          before =
              ((existing['stock'] ?? existing['current_stock']) as num?)
                  ?.toInt() ??
              before;
          resolvedName = existing['name']?.toString() ?? resolvedName;
          diff = actualPhysicalStock - before;
          movement = movement.copyWith(
            productName: resolvedName,
            quantity: diff,
            stockBefore: before,
          );
          await _syncStore.upsertStockMovement(movement, isSynced: 0);
        }

        await client
            .from('products')
            .update({
              usesCurrentStockCol ? 'current_stock' : 'stock':
                  actualPhysicalStock,
              'is_active': actualPhysicalStock > 0,
            })
            .eq('id', productId);
        await _syncStore.markProductSynced(productId);

        try {
          await _upsertMovementPayload(movement);
          await _syncStore.markStockMovementSynced(movement.id);
          final demoMoveIdx = _demoStockMovements.indexWhere(
            (m) => m.id == movement.id,
          );
          if (demoMoveIdx != -1) {
            _demoStockMovements[demoMoveIdx] = movement.copyWith(isSynced: 1);
          }
        } catch (moveErr) {
          debugPrint('Notice: stock_movements insert queued offline: $moveErr');
        }

        await fetchProducts();
        await fetchStockMovements();
        return true;
      } catch (e) {
        debugPrint('Error stockOpname Supabase (queued is_synced=0): $e');
        return demoIndex != -1;
      }
    }

    return demoIndex != -1;
  }

  Future<List<StockMovementModel>> fetchStockMovementsOfflineSafe() async {
    final productNameById = <String, String>{
      for (final p in _demoProducts) p.id: p.name,
    };
    final map = <String, StockMovementModel>{};
    for (final m in _demoStockMovements) {
      map[m.id] = _enrichMovementNames(m, productNameById);
    }
    for (final m in _syncStore.getCachedStockMovements()) {
      map[m.id] = _enrichMovementNames(m, productNameById);
    }
    return map.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  // =========================================================================
  // SHIFTS (CASH DRAWER SYNC)
  // =========================================================================

  Future<List<ShiftRecordModel>> fetchShifts() async {
    await _syncStore.ensureLoaded();
    if (isConnected && _shiftsTableAvailable) {
      try {
        final data = await client
            .from('shifts')
            .select()
            .order('opened_at', ascending: false)
            .limit(50);
        final remote = (data as List)
            .map((e) => ShiftRecordModel.fromMap(Map<String, dynamic>.from(e)))
            .toList();
        final merged = await _syncStore.mergeRemoteShifts(remote);
        _shiftsStreamController.add(merged);
        return merged;
      } catch (e) {
        final msg = e.toString().toLowerCase();
        if (msg.contains('does not exist') ||
            msg.contains('could not find the table') ||
            msg.contains('42p01') ||
            msg.contains('pgrst205')) {
          _shiftsTableAvailable = false;
        } else {
          debugPrint('Error fetchShifts: $e');
        }
      }
    }
    final cached = _syncStore.getCachedShifts();
    _shiftsStreamController.add(cached);
    return cached;
  }

  Future<bool> saveShiftRecord(ShiftRecordModel shift) async {
    final dirtyShift = shift.copyWith(isSynced: 0, updatedAt: DateTime.now());
    await _syncStore.upsertShift(dirtyShift, isSynced: 0);
    _shiftsStreamController.add(_syncStore.getCachedShifts());

    if (isConnected && _shiftsTableAvailable) {
      try {
        await client
            .from('shifts')
            .upsert(
              dirtyShift.toMap(
                validCashierUuid: _isValidUuid(dirtyShift.cashierId),
              ),
            );
        await _syncStore.markShiftSynced(dirtyShift.id);
        _shiftsStreamController.add(_syncStore.getCachedShifts());
        return true;
      } catch (e) {
        final msg = e.toString().toLowerCase();
        if (msg.contains('does not exist') ||
            msg.contains('could not find the table') ||
            msg.contains('42p01') ||
            msg.contains('pgrst205')) {
          _shiftsTableAvailable = false;
        } else {
          debugPrint('Error saveShiftRecord (queued is_synced=0): $e');
        }
      }
    }
    return true;
  }

  // =========================================================================
  // ORDERS & POS TRANSACTIONS
  // =========================================================================

  Future<void> _upsertPaymentRemote(PaymentModel payment) async {
    try {
      await client.from('payments').upsert(payment.toMap());
    } catch (_) {
      final livePaymentData = {
        'id': payment.id,
        'order_id': payment.orderId,
        'payment_method': payment.paymentMethod == 'cashless'
            ? 'qris'
            : payment.paymentMethod,
        'amount_paid': payment.amountPaid,
        'change_amount': payment.changeAmount,
        'payment_status': payment.paymentStatus,
        'created_at': payment.paidAt.toIso8601String(),
      };
      await client.from('payments').upsert(livePaymentData);
    }
  }

  Future<void> _pushOrderToSupabase(
    OrderModel order,
    PaymentModel? payment,
  ) async {
    final orderData = Map<String, dynamic>.from(order.toMap());
    if (!_isValidUuid(orderData['table_id'])) {
      orderData['table_id'] = null;
    }
    if (!_isValidUuid(orderData['customer_id'])) {
      orderData['customer_id'] = null;
    }
    if (!_isValidUuid(orderData['cashier_id'])) {
      orderData['cashier_id'] = null;
    }

    final mappedItemsData = order.items.map((e) {
      final itemMap = Map<String, dynamic>.from(e.toMap());
      if (!_isValidUuid(itemMap['product_id'])) {
        itemMap['product_id'] = null;
      }
      return itemMap;
    }).toList();

    bool usedLiveSchema = false;
    try {
      await client.from('orders').upsert(orderData);
      if (mappedItemsData.isNotEmpty) {
        await client.from('order_items').upsert(mappedItemsData);
      }
      if (payment != null) {
        await _upsertPaymentRemote(payment);
      }
    } catch (schemaErr) {
      usedLiveSchema = true;
      debugPrint(
        'Notice: retrying pushOrder with live Supabase schema: $schemaErr',
      );
      final liveOrderData = {
        'id': order.id,
        'order_number': order.invoiceNumber,
        'order_type': order.orderType,
        if (_isValidUuid(order.customerId)) 'customer_id': order.customerId,
        'customer_name': order.customerName ?? 'Pelanggan',
        'status': order.status,
        'subtotal': order.subtotalAmount,
        'tax': order.taxAmount,
        'total_amount': order.totalAmount,
        'notes': order.notes,
        'created_at': order.createdAt.toIso8601String(),
      };
      final liveItemsData = order.items
          .where((e) => _isValidUuid(e.productId))
          .map(
            (e) => {
              'id': e.id,
              'order_id': order.id,
              'product_id': e.productId,
              'quantity': e.quantity,
              'unit_price': e.unitPrice,
              'subtotal': e.subtotal,
            },
          )
          .toList();

      await client.from('orders').upsert(liveOrderData);
      if (liveItemsData.isNotEmpty) {
        await client.from('order_items').upsert(liveItemsData);
      }
      if (payment != null) {
        try {
          await _upsertPaymentRemote(payment);
        } catch (payErr) {
          debugPrint('Notice: live payments upsert skipped: $payErr');
        }
      }
    }

    // Ensure stock_movements & product stock are synced without double-deduction
    if (_isValidUuid(order.id)) {
      List remoteMoves = [];
      try {
        final rows = await client
            .from('stock_movements')
            .select()
            .eq('reference_id', order.id);
        remoteMoves = rows as List;
      } catch (_) {}

      final pendingOrderMovements = _syncStore
          .getUnsyncedStockMovements()
          .where((m) => m.referenceId == order.id)
          .toList();

      for (final mov in pendingOrderMovements) {
        if (!_isValidUuid(mov.productId)) {
          await _syncStore.markStockMovementSynced(mov.id);
          continue;
        }
        final matchingRemote = remoteMoves
            .where((r) => r['product_id']?.toString() == mov.productId)
            .toList();
        if (matchingRemote.isNotEmpty) {
          // DB trigger handled stock deduction & movement insert; deduplicate local record
          final remoteRow = StockMovementModel.fromMap(
            Map<String, dynamic>.from(matchingRemote.first),
          );
          if (_isValidUuid(mov.actorId) && remoteRow.actorId == null) {
            try {
              await client
                  .from('stock_movements')
                  .update({'created_by': mov.actorId})
                  .eq('id', remoteRow.id);
            } catch (_) {}
          }
          await _syncStore.replaceStockMovementWithRemote(
            localId: mov.id,
            remote: remoteRow.copyWith(
              actorId: remoteRow.actorId ?? mov.actorId,
              actorName: remoteRow.actorName ?? mov.actorName,
              productName: mov.productName,
            ),
          );
          await _syncStore.markProductSynced(mov.productId);
        } else {
          // DB trigger did not run; push stock update & stock_movement directly
          try {
            final prodCol = usedLiveSchema ? 'current_stock' : 'stock';
            await client
                .from('products')
                .update({
                  prodCol: mov.stockAfter,
                  'is_active': mov.stockAfter > 0,
                })
                .eq('id', mov.productId);
            await _syncStore.markProductSynced(mov.productId);
          } catch (_) {}
          await _upsertMovementPayload(mov);
          await _syncStore.markStockMovementSynced(mov.id);
        }
      }
    }
  }

  List<OrderModel> _collectMergedLocalOrders() {
    final map = <String, OrderModel>{
      for (final o in _demoOrders) o.id: o,
      for (final o in _localFallbackOrders) o.id: o,
      for (final cached in _syncStore.getCachedOrders()) cached.id: cached,
    };
    for (final unsynced in _syncStore.getUnsyncedOrders()) {
      map[unsynced.id] = unsynced;
    }
    final list = map.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  Future<List<OrderModel>> fetchOrders({String? filterCustomerId}) async {
    await _syncStore.ensureLoaded();
    if (isConnected) {
      try {
        final ordersData = await client
            .from('orders')
            .select()
            .order('created_at', ascending: false)
            .limit(100);

        final List<Map<String, dynamic>> orderRows = (ordersData as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        final seenOrderIds = orderRows
            .map((o) => o['id']?.toString())
            .whereType<String>()
            .toSet();

        final effectiveCustomerUuid = _isValidUuid(filterCustomerId)
            ? filterCustomerId!
            : (_isValidUuid(client.auth.currentUser?.id)
                  ? client.auth.currentUser!.id
                  : null);
        if (effectiveCustomerUuid != null) {
          try {
            final userOrdersData = await client
                .from('orders')
                .select()
                .eq('customer_id', effectiveCustomerUuid)
                .order('created_at', ascending: false)
                .limit(100);
            for (final raw in (userOrdersData as List)) {
              final row = Map<String, dynamic>.from(raw as Map);
              final rid = row['id']?.toString();
              if (rid != null && rid.isNotEmpty && seenOrderIds.add(rid)) {
                orderRows.add(row);
              }
            }
          } catch (userPullErr) {
            debugPrint(
              'Notice: user-scoped orders pull skipped: $userPullErr',
            );
          }
        }

        final orderIds = orderRows
            .map((o) => o['id']?.toString())
            .whereType<String>()
            .toList();

        final Map<String, String> paymentByOrderId = {};
        if (orderIds.isNotEmpty) {
          try {
            final paymentsData = await client
                .from('payments')
                .select('order_id, payment_method')
                .inFilter('order_id', orderIds);
            for (final p in (paymentsData as List)) {
              final oid = p['order_id']?.toString();
              final method = p['payment_method']?.toString().toLowerCase();
              if (oid != null && method != null && method.isNotEmpty) {
                paymentByOrderId[oid] = method;
              }
            }
          } catch (payErr) {
            debugPrint('Notice: fetch payments in fetchOrders failed: $payErr');
          }
        }

        // Cache product names so live Supabase order_items (without product_name col) still display real names
        final Map<String, String> productNameById = {
          for (final p in _demoProducts) p.id: p.name,
        };
        if (orderRows.isNotEmpty) {
          try {
            final prodRows = await client.from('products').select('id, name');
            for (final p in (prodRows as List)) {
              final pid = p['id']?.toString();
              final pname = p['name']?.toString();
              if (pid != null && pname != null && pname.isNotEmpty) {
                productNameById[pid] = pname;
              }
            }
          } catch (_) {}
        }

        final Map<String, List<OrderItemModel>> itemsByOrderId = {};
        if (orderIds.isNotEmpty) {
          try {
            final batchedItems = await client
                .from('order_items')
                .select()
                .inFilter('order_id', orderIds);
            for (final raw in (batchedItems as List)) {
              final map = Map<String, dynamic>.from(raw as Map);
              if (map['product_name'] == null ||
                  map['product_name'].toString().trim().isEmpty) {
                final pid = map['product_id']?.toString();
                if (pid != null && productNameById.containsKey(pid)) {
                  map['product_name'] = productNameById[pid];
                }
              }
              final item = OrderItemModel.fromMap(map);
              itemsByOrderId.putIfAbsent(item.orderId, () => []).add(item);
            }
          } catch (_) {
            for (final oid in orderIds) {
              final itemsData = await client
                  .from('order_items')
                  .select()
                  .eq('order_id', oid);
              final items = (itemsData as List).map((raw) {
                final map = Map<String, dynamic>.from(raw as Map);
                if (map['product_name'] == null ||
                    map['product_name'].toString().trim().isEmpty) {
                  final pid = map['product_id']?.toString();
                  if (pid != null && productNameById.containsKey(pid)) {
                    map['product_name'] = productNameById[pid];
                  }
                }
                return OrderItemModel.fromMap(map);
              }).toList();
              itemsByOrderId[oid] = items;
            }
          }
        }

        final List<OrderModel> remoteOrders = orderRows.map((o) {
          final oid = o['id']?.toString() ?? '';
          return OrderModel.fromMap(
            o,
            items: itemsByOrderId[oid] ?? const [],
            paymentMethod: paymentByOrderId[oid],
          );
        }).toList();

        final merged = await _syncStore.mergeRemoteOrders(remoteOrders);
        final dbIds = remoteOrders.map((e) => e.id).toSet();
        final fullOrders = <OrderModel>[...merged];
        for (final localOrder in _localFallbackOrders) {
          if (!dbIds.contains(localOrder.id) &&
              !fullOrders.any((o) => o.id == localOrder.id)) {
            fullOrders.add(localOrder);
          }
        }
        fullOrders.sort((a, b) => b.createdAt.compareTo(a.createdAt));

        _ordersStreamController.add(fullOrders);
        return fullOrders;
      } catch (e) {
        debugPrint('Error fetchOrders: $e');
      }
    }

    final offlineList = _collectMergedLocalOrders();
    _ordersStreamController.add(offlineList);
    return offlineList;
  }

  Future<OrderModel?> createOrder({
    required String orderType, // 'dine_in', 'takeaway', 'delivery'
    String? tableId,
    String? tableNumber,
    String? customerId,
    String? customerName,
    String? customerPhone,
    String? deliveryAddress,
    String? cashierId,
    String? cashierName,
    required List<OrderItemModel> items,
    required String paymentMethod, // 'cash', 'qris', 'transfer'
    required double amountPaid,
    required double changeAmount,
    String? generalNotes,
    String initialStatus = OrderStatuses.pending,
  }) async {
    final orderId = const Uuid().v4();
    final now = DateTime.now();
    final dateCode =
        "${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}";
    final count = _demoOrders.length + _localFallbackOrders.length + 1;
    final invoiceNumber = "INV/$dateCode/${count.toString().padLeft(4, '0')}";

    double subtotal = 0.0;
    double totalHpp = 0.0;

    final List<OrderItemModel> mappedItems = [];
    for (final item in items) {
      subtotal += item.subtotal;
      totalHpp += (item.hpp * item.quantity);
      mappedItems.add(
        item.copyWith(id: const Uuid().v4(), orderId: orderId, isSynced: 0),
      );
    }

    final settings = StoreSettingsService.instance;
    final taxAmount = settings.calculateTax(subtotal);
    final appliedTaxRate = settings.isTaxEnabled ? settings.taxRate : 0.0;
    final appliedTaxLabel = settings.isTaxEnabled ? settings.taxLabel : null;
    final totalAmount = subtotal + taxAmount;

    String? finalNotes = generalNotes;
    if (orderType == 'delivery' &&
        deliveryAddress != null &&
        deliveryAddress.isNotEmpty) {
      finalNotes =
          "📍 [DELIVERY] Alamat: $deliveryAddress | HP: ${customerPhone ?? '-'}${generalNotes != null && generalNotes.isNotEmpty ? ' | Catatan: $generalNotes' : ''}";
    }

    final effectiveCustomerId =
        (customerId != null && customerId.trim().isNotEmpty)
        ? customerId.trim()
        : AuthService.instance.currentProfile?.id;

    final order = OrderModel(
      id: orderId,
      invoiceNumber: invoiceNumber,
      orderType: orderType,
      tableId: tableId,
      tableNumber: tableNumber,
      customerId: effectiveCustomerId,
      customerName: customerName,
      customerPhone: customerPhone,
      deliveryAddress: deliveryAddress,
      cashierId: cashierId,
      cashierName: cashierName,
      status: initialStatus,
      subtotalAmount: subtotal,
      taxAmount: taxAmount,
      taxRate: appliedTaxRate,
      taxLabel: appliedTaxLabel,
      totalAmount: totalAmount,
      totalHpp: totalHpp,
      notes: finalNotes,
      createdAt: now,
      updatedAt: now,
      items: mappedItems,
      paymentMethod: paymentMethod,
      isSynced: 0,
    );

    final payment = PaymentModel(
      id: const Uuid().v4(),
      orderId: orderId,
      paymentMethod: paymentMethod,
      amountPaid: amountPaid,
      changeAmount: changeAmount,
      paymentStatus:
          initialStatus == OrderStatuses.waitingValidation &&
              paymentMethod == 'cash'
          ? 'pending'
          : 'paid',
      paidAt: now,
      isSynced: 0,
    );

    // 1. Always persist order, owner link & payment locally first with is_synced = 0
    await _syncStore.upsertOrder(order, isSynced: 0);
    await _syncStore.linkOrderOwner(
      orderId,
      customerId: effectiveCustomerId,
      email: AuthService.instance.currentProfile?.email,
    );
    await _syncStore.upsertPayment(payment, isSynced: 0);

    // 2. Always deduct local cached stock & record OUT mutation log (`qty_change` negative)
    final resolvedActorId = _resolveCurrentActorId(cashierId ?? customerId);
    final resolvedActorName = cashierId != null
        ? _resolveCurrentActorName(cashierName, resolvedActorId)
        : (customerName != null && customerName.trim().isNotEmpty
              ? '${customerName.trim()} (Pelanggan)'
              : _resolveCurrentActorName(cashierName, resolvedActorId));

    for (final item in mappedItems) {
      if (item.productId != null) {
        final pIdx = _demoProducts.indexWhere((p) => p.id == item.productId);
        if (pIdx != -1) {
          final p = _demoProducts[pIdx];
          if (p.trackStock) {
            final newStock = (p.stock - item.quantity).clamp(0, 999999);
            final updatedProd = p.copyWith(
              stock: newStock,
              isSynced: 0,
              updatedAt: now,
            );
            _demoProducts[pIdx] = updatedProd;
            await _syncStore.upsertProduct(updatedProd, isSynced: 0);

            final outMovement = StockMovementModel(
              id: const Uuid().v4(),
              productId: p.id,
              productName: p.name,
              type: 'out',
              quantity: -item.quantity,
              stockBefore: p.stock,
              stockAfter: newStock,
              referenceId: orderId,
              notes: 'Penjualan $invoiceNumber',
              actorId: resolvedActorId,
              actorName: resolvedActorName,
              createdAt: now,
              isSynced: 0,
            );
            _demoStockMovements.insert(0, outMovement);
            await _syncStore.upsertStockMovement(outMovement, isSynced: 0);
          }
        } else {
          // Product not in _demoProducts cache yet (live Supabase item): still log OUT movement cleanly
          final outMovement = StockMovementModel(
            id: const Uuid().v4(),
            productId: item.productId!,
            productName: item.productName,
            type: 'out',
            quantity: -item.quantity,
            stockBefore: 0,
            stockAfter: 0,
            referenceId: orderId,
            notes: 'Penjualan $invoiceNumber',
            actorId: resolvedActorId,
            actorName: resolvedActorName,
            createdAt: now,
            isSynced: 0,
          );
          _demoStockMovements.insert(0, outMovement);
          await _syncStore.upsertStockMovement(outMovement, isSynced: 0);
        }
      }
    }

    _productsStreamController.add(List.from(_demoProducts));
    _stockMovementsStreamController.add(await fetchStockMovementsOfflineSafe());

    if (isConnected) {
      try {
        await _pushOrderToSupabase(order, payment);
        await _syncStore.markOrderAndChildrenSynced(order.id);

        if (orderType == 'dine_in' &&
            tableId != null &&
            initialStatus != OrderStatuses.waitingValidation) {
          try {
            await updateTableStatus(tableId, 'occupied', orderId: orderId);
          } catch (_) {}
        }

        await Future.wait([
          fetchOrders(),
          fetchProducts(),
          fetchStockMovements(),
        ]);
        if (initialStatus == OrderStatuses.pending) {
          _newOrderAlertController.add(order.copyWith(isSynced: 1));
        }
        return order.copyWith(isSynced: 1);
      } catch (e) {
        debugPrint(
          'Error createOrder Supabase (saved offline is_synced=0): $e',
        );
        _localFallbackOrders.insert(0, order);
        await fetchOrders();
        if (initialStatus == OrderStatuses.pending) {
          _newOrderAlertController.add(order);
        }
        return order;
      }
    }

    // Offline / Demo mode execution
    _demoOrders.insert(0, order);

    if (orderType == 'dine_in' &&
        tableId != null &&
        initialStatus != OrderStatuses.waitingValidation) {
      await updateTableStatus(tableId, 'occupied', orderId: orderId);
    }

    _ordersStreamController.add(List.from(_demoOrders));
    if (initialStatus == OrderStatuses.pending) {
      _newOrderAlertController.add(order);
    }

    return order;
  }

  bool _isOfflineNetworkError(Object error) {
    if (!kIsWeb && error is SocketException) return true;
    if (error is TimeoutException) return true;
    final lower = error.toString().toLowerCase();
    return lower.contains('socketexception') ||
        lower.contains('failed host lookup') ||
        lower.contains('connection refused') ||
        lower.contains('connection reset') ||
        lower.contains('network is unreachable') ||
        lower.contains('timed out');
  }

  String _formatOrderError(Object error) {
    if (error is PostgrestException) {
      final code = error.code != null ? ' [${error.code}]' : '';
      return '${error.message}$code';
    }
    return error.toString().replaceFirst('Bad state: ', '').trim();
  }

  Future<bool> updateOrderStatus(String orderId, String newStatus) async {
    _lastOrderError = null;
    final now = DateTime.now();

    final fallbackIdx = _localFallbackOrders.indexWhere((o) => o.id == orderId);
    final demoIdx = _demoOrders.indexWhere((o) => o.id == orderId);
    final cachedOrder = _syncStore.getOrderById(orderId);

    final OrderModel? previousOrder = fallbackIdx != -1
        ? _localFallbackOrders[fallbackIdx]
        : (demoIdx != -1 ? _demoOrders[demoIdx] : cachedOrder);

    if (previousOrder != null) {
      final updatedOrder = previousOrder.copyWith(
        status: newStatus,
        updatedAt: now,
        isSynced: 0,
      );
      if (fallbackIdx != -1) {
        _localFallbackOrders[fallbackIdx] = updatedOrder;
      }
      if (demoIdx != -1) {
        _demoOrders[demoIdx] = updatedOrder;
      }
      await _syncStore.upsertOrder(updatedOrder, isSynced: 0);

      if (previousOrder.status == OrderStatuses.waitingValidation &&
          (newStatus == OrderStatuses.pending ||
              newStatus == OrderStatuses.processing)) {
        _newOrderAlertController.add(updatedOrder);
      }
    }

    // Also update payment status locally if Cashier validated pending cash order
    final existingPay = _syncStore.getPaymentForOrder(orderId);
    PaymentModel? previousPay;
    if (existingPay != null &&
        existingPay.paymentStatus != 'paid' &&
        (newStatus == OrderStatuses.pending ||
            newStatus == OrderStatuses.processing)) {
      previousPay = existingPay;
      await _syncStore.upsertPayment(
        existingPay.copyWith(paymentStatus: 'paid', isSynced: 0),
        isSynced: 0,
      );
    }

    if (isConnected) {
      try {
        if (_isValidUuid(orderId)) {
          List<dynamic> updatedRows;
          try {
            updatedRows = await client
                .from('orders')
                .update({
                  'status': newStatus,
                  'updated_at': now.toIso8601String(),
                })
                .eq('id', orderId)
                .select('id, status');
          } catch (colErr) {
            final msg = colErr.toString().toLowerCase();
            if (msg.contains('updated_at') &&
                (msg.contains('column') || msg.contains('schema cache'))) {
              updatedRows = await client
                  .from('orders')
                  .update({'status': newStatus})
                  .eq('id', orderId)
                  .select('id, status');
            } else {
              rethrow;
            }
          }

          if (updatedRows.isEmpty) {
            throw StateError(
              'Update status ditolak oleh RLS Supabase atau pesanan tidak ditemukan (0 baris diperbarui).',
            );
          }

          if (newStatus == OrderStatuses.pending ||
              newStatus == OrderStatuses.processing) {
            try {
              await client
                  .from('payments')
                  .update({'payment_status': 'paid'})
                  .eq('order_id', orderId)
                  .eq('payment_status', 'pending');
            } catch (payErr) {
              debugPrint('Notice: update payment_status skipped: $payErr');
            }
          }
          await _syncStore.markOrderAndChildrenSynced(orderId);
        }

        if (newStatus == OrderStatuses.completed ||
            newStatus == OrderStatuses.cancelled) {
          final String? matchedTableId = previousOrder?.tableId;
          if (matchedTableId != null) {
            try {
              await updateTableStatus(
                matchedTableId,
                'available',
                orderId: null,
              );
            } catch (_) {}
          }
        }

        await fetchOrders();
        return true;
      } catch (e) {
        debugPrint('Error updateOrderStatus ($orderId -> $newStatus): $e');
        if (_isOfflineNetworkError(e) && previousOrder != null) {
          // Offline / connection drop: retain is_synced = 0 locally for auto-sync
          await fetchOrders();
          return true;
        }

        // Database / RLS / constraint error: rollback local state and surface error
        if (previousOrder != null) {
          if (fallbackIdx != -1) {
            _localFallbackOrders[fallbackIdx] = previousOrder;
          }
          if (demoIdx != -1) {
            _demoOrders[demoIdx] = previousOrder;
          }
          await _syncStore.upsertOrder(
            previousOrder,
            isSynced: previousOrder.isSynced,
          );
        }
        if (previousPay != null) {
          await _syncStore.upsertPayment(
            previousPay,
            isSynced: previousPay.isSynced,
          );
        }
        _lastOrderError = 'Gagal memperbarui status: ${_formatOrderError(e)}';
        _ordersStreamController.add(_collectMergedLocalOrders());
        return false;
      }
    }

    if (previousOrder == null) {
      _lastOrderError = 'Pesanan tidak ditemukan untuk diperbarui.';
      return false;
    }

    if (previousOrder.tableId != null) {
      if (newStatus == OrderStatuses.pending ||
          newStatus == OrderStatuses.processing) {
        await updateTableStatus(
          previousOrder.tableId!,
          'occupied',
          orderId: orderId,
        );
      } else if (newStatus == OrderStatuses.completed ||
          newStatus == OrderStatuses.cancelled) {
        await updateTableStatus(
          previousOrder.tableId!,
          'available',
          orderId: null,
        );
      }
    }

    _ordersStreamController.add(_collectMergedLocalOrders());
    return true;
  }

  Future<bool> toggleOrderItemCompleted(
    String orderId,
    String itemId,
    bool completed,
  ) async {
    bool updatedLocally = false;
    final fallbackIdx = _localFallbackOrders.indexWhere((o) => o.id == orderId);
    if (fallbackIdx != -1) {
      final order = _localFallbackOrders[fallbackIdx];
      final itemIdx = order.items.indexWhere((i) => i.id == itemId);
      if (itemIdx != -1) {
        final updatedItems = List<OrderItemModel>.from(order.items);
        updatedItems[itemIdx] = updatedItems[itemIdx].copyWith(
          isCompleted: completed,
          isSynced: 0,
        );
        _localFallbackOrders[fallbackIdx] = order.copyWith(items: updatedItems);
        await _syncStore.upsertOrder(
          _localFallbackOrders[fallbackIdx],
          isSynced: order.isSynced,
        );
        updatedLocally = true;
      }
    }

    final oIdx = _demoOrders.indexWhere((o) => o.id == orderId);
    if (oIdx != -1) {
      final order = _demoOrders[oIdx];
      final itemIdx = order.items.indexWhere((i) => i.id == itemId);
      if (itemIdx != -1) {
        final updatedItems = List<OrderItemModel>.from(order.items);
        updatedItems[itemIdx] = updatedItems[itemIdx].copyWith(
          isCompleted: completed,
          isSynced: 0,
        );
        _demoOrders[oIdx] = order.copyWith(items: updatedItems);
        await _syncStore.upsertOrder(
          _demoOrders[oIdx],
          isSynced: order.isSynced,
        );
        updatedLocally = true;
      }
    }

    final cachedOrder = _syncStore.getOrderById(orderId);
    if (!updatedLocally && cachedOrder != null) {
      final itemIdx = cachedOrder.items.indexWhere((i) => i.id == itemId);
      if (itemIdx != -1) {
        final updatedItems = List<OrderItemModel>.from(cachedOrder.items);
        updatedItems[itemIdx] = updatedItems[itemIdx].copyWith(
          isCompleted: completed,
          isSynced: 0,
        );
        await _syncStore.upsertOrder(
          cachedOrder.copyWith(items: updatedItems),
          isSynced: cachedOrder.isSynced,
        );
        updatedLocally = true;
      }
    }
    if (updatedLocally && !isConnected) {
      _ordersStreamController.add(_collectMergedLocalOrders());
    }

    if (isConnected) {
      try {
        await client
            .from('order_items')
            .update({'is_completed': completed})
            .eq('id', itemId);
        await _syncStore.markOrderItemSynced(orderId, itemId);
        await fetchOrders();
        return true;
      } catch (e) {
        debugPrint('Error toggleOrderItemCompleted (queued offline): $e');
        if (updatedLocally) {
          await fetchOrders();
          return true;
        }
      }
    }

    return updatedLocally;
  }

  /// Marks all items in [orderId] as completed (used when kitchen finishes an order directly).
  Future<bool> markAllOrderItemsCompleted(String orderId) async {
    bool updatedLocally = false;
    final fallbackIdx = _localFallbackOrders.indexWhere((o) => o.id == orderId);
    if (fallbackIdx != -1) {
      final order = _localFallbackOrders[fallbackIdx];
      final updated = order.copyWith(
        items: order.items
            .map((i) => i.copyWith(isCompleted: true, isSynced: 0))
            .toList(),
      );
      _localFallbackOrders[fallbackIdx] = updated;
      await _syncStore.upsertOrder(updated, isSynced: order.isSynced);
      updatedLocally = true;
    }

    final oIdx = _demoOrders.indexWhere((o) => o.id == orderId);
    if (oIdx != -1) {
      final order = _demoOrders[oIdx];
      final updated = order.copyWith(
        items: order.items
            .map((i) => i.copyWith(isCompleted: true, isSynced: 0))
            .toList(),
      );
      _demoOrders[oIdx] = updated;
      await _syncStore.upsertOrder(updated, isSynced: order.isSynced);
      updatedLocally = true;
    }

    final cachedOrder = _syncStore.getOrderById(orderId);
    if (!updatedLocally && cachedOrder != null) {
      final updated = cachedOrder.copyWith(
        items: cachedOrder.items
            .map((i) => i.copyWith(isCompleted: true, isSynced: 0))
            .toList(),
      );
      await _syncStore.upsertOrder(updated, isSynced: cachedOrder.isSynced);
      updatedLocally = true;
    }
    if (updatedLocally && !isConnected) {
      _ordersStreamController.add(_collectMergedLocalOrders());
    }

    if (isConnected) {
      try {
        if (_isValidUuid(orderId)) {
          await client
              .from('order_items')
              .update({'is_completed': true})
              .eq('order_id', orderId);
          final targetOrder = _syncStore.getOrderById(orderId);
          if (targetOrder != null) {
            for (final item in targetOrder.items) {
              await _syncStore.markOrderItemSynced(orderId, item.id);
            }
          }
        }
      } catch (e) {
        debugPrint('Error markAllOrderItemsCompleted (queued offline): $e');
      }
    }

    return updatedLocally;
  }

  // =========================================================================
  // INITIAL DEMO DATA GENERATOR
  // =========================================================================

  void _initDemoData() {
    if (_demoCategories.isNotEmpty) return;

    _demoCategories.addAll([
      CategoryModel(id: 'c1', name: 'Espresso', icon: 'coffee', sortOrder: 1),
      CategoryModel(
        id: 'c2',
        name: 'Non-Coffee',
        icon: 'local_drink',
        sortOrder: 2,
      ),
      CategoryModel(
        id: 'c3',
        name: 'Manual Brew',
        icon: 'coffee_maker',
        sortOrder: 3,
      ),
      CategoryModel(
        id: 'c4',
        name: 'Pastry & Food',
        icon: 'cake',
        sortOrder: 4,
      ),
      CategoryModel(id: 'c5', name: 'Beans', icon: 'grain', sortOrder: 5),
    ]);

    _demoTables.addAll([
      TableModel(
        id: 't1',
        tableNumber: 'Meja 01',
        area: 'Indoor',
        capacity: 4,
        status: 'available',
      ),
      TableModel(
        id: 't2',
        tableNumber: 'Meja 02',
        area: 'Indoor',
        capacity: 2,
        status: 'available',
      ),
      TableModel(
        id: 't3',
        tableNumber: 'Meja 03',
        area: 'Indoor',
        capacity: 4,
        status: 'available',
      ),
      TableModel(
        id: 't4',
        tableNumber: 'Meja 04',
        area: 'Indoor',
        capacity: 4,
        status: 'available',
      ),
      TableModel(
        id: 't5',
        tableNumber: 'Meja M-05',
        area: 'Indoor',
        capacity: 4,
        status: 'available',
      ),
      TableModel(
        id: 't6',
        tableNumber: 'Outdoor 01',
        area: 'Outdoor',
        capacity: 4,
        status: 'available',
      ),
      TableModel(
        id: 't7',
        tableNumber: 'Outdoor 02',
        area: 'Outdoor',
        capacity: 4,
        status: 'available',
      ),
      TableModel(
        id: 't8',
        tableNumber: 'VIP Lounge',
        area: 'VIP',
        capacity: 8,
        status: 'available',
      ),
    ]);

    _demoProducts.addAll([
      ProductModel(
        id: 'p1',
        categoryId: 'c1',
        name: 'COFFI Aren',
        description:
            'Espresso khas COFFI dengan paduan susu segar dan gula aren asli yang creamy.',
        price: 22000,
        costPrice: 10500,
        stock: 35,
        minStock: 10,
        trackStock: true,
        isActive: true,
        imageUrl: 'assets/images/products/coffi_aren.png',
      ),
      ProductModel(
        id: 'p_croissant',
        categoryId: 'c4',
        name: 'Almond Croissant',
        description: 'Signature Flaky Pastry',
        price: 25000,
        costPrice: 10000,
        stock: 25,
        minStock: 5,
        trackStock: true,
        isActive: true,
        imageUrl: 'assets/images/products/almond_croissant.png',
      ),
      ProductModel(
        id: 'p2',
        categoryId: 'c1',
        name: 'Iced Americano',
        description: 'Double Shot, Premium Arabica',
        price: 24000,
        costPrice: 6500,
        stock: 40,
        minStock: 10,
        trackStock: true,
        isActive: true,
        imageUrl: 'assets/images/products/iced_americano.png',
      ),
      ProductModel(
        id: 'p3',
        categoryId: 'c1',
        name: 'Cafe Latte',
        description: 'Classic Steamed Milk & Espresso',
        price: 32000,
        costPrice: 12000,
        stock: 25,
        minStock: 5,
        trackStock: true,
        isActive: true,
        imageUrl: 'assets/images/products/cafe_latte.png',
      ),
      ProductModel(
        id: 'p4',
        categoryId: 'c2',
        name: 'Matcha Zen Latte',
        description: 'Uji Matcha, Honey, Fresh Milk',
        price: 38000,
        costPrice: 14000,
        stock: 20,
        minStock: 5,
        trackStock: true,
        isActive: true,
        imageUrl: 'assets/images/products/matcha_latte.png',
      ),
      ProductModel(
        id: 'p5',
        categoryId: 'c2',
        name: 'Dark Choco Blast',
        description: '70% Cocoa, Thick Cream',
        price: 35000,
        costPrice: 13000,
        stock: 22,
        minStock: 5,
        trackStock: true,
        isActive: true,
        imageUrl: 'assets/images/products/dark_choco.png',
      ),
      ProductModel(
        id: 'p6_thai',
        categoryId: 'c2',
        name: 'Royal Thai Tea',
        description: 'Traditional Thai Black Tea',
        price: 26000,
        costPrice: 8500,
        stock: 30,
        minStock: 5,
        trackStock: true,
        isActive: true,
        imageUrl: 'assets/images/products/royal_thai_tea.png',
      ),
      ProductModel(
        id: 'p6',
        categoryId: 'c3',
        name: 'Nasi Goreng Spesial',
        description: 'Nasi goreng harum bumbu rempah dengan telur mata sapi',
        price: 32000,
        costPrice: 14000,
        stock: 15,
        minStock: 5,
        trackStock: true,
        isActive: true,
        imageUrl: 'assets/images/products/nasi_goreng.png',
      ),
      ProductModel(
        id: 'p7',
        categoryId: 'c4',
        name: 'French Fries BBQ',
        description: 'Kentang goreng renyah dengan bumbu tabur BBQ',
        price: 18000,
        costPrice: 7000,
        stock: 4, // Low stock demo!
        minStock: 5,
        trackStock: true,
        isActive: true,
        imageUrl: 'assets/images/products/french_fries.png',
      ),
      ProductModel(
        id: 'p8',
        categoryId: 'c4',
        name: 'Roti Bakar Coklat Keju',
        description: 'Roti panggang mentega dengan meses dan keju melimpah',
        price: 20000,
        costPrice: 8000,
        stock: 12,
        minStock: 4,
        trackStock: true,
        isActive: true,
        imageUrl: 'assets/images/products/roti_bakar.png',
      ),
      ProductModel(
        id: 'p9',
        categoryId: 'c5',
        name: 'Butter Croissant',
        description: 'Flaky, French Butter base',
        price: 22000,
        costPrice: 11500,
        stock: 12,
        minStock: 3,
        trackStock: true,
        isActive: true,
        imageUrl: 'assets/images/products/butter_croissant.png',
      ),
    ]);

    // Initial demo order for Kitchen Display demonstration
    final demoOrderId = 'ord_demo_01';
    final demoItems = [
      OrderItemModel(
        id: 'item_1',
        orderId: demoOrderId,
        productId: 'p1',
        productName: 'Kopi Susu Aren',
        quantity: 2,
        unitPrice: 22000,
        hpp: 8500,
        subtotal: 44000,
        notes: 'Dingin (Iced), Less Sugar, Es Sedikit',
      ),
      OrderItemModel(
        id: 'item_2',
        orderId: demoOrderId,
        productId: 'p7',
        productName: 'French Fries BBQ',
        quantity: 1,
        unitPrice: 18000,
        hpp: 7000,
        subtotal: 18000,
        notes: 'Saus sambal dipisah',
      ),
    ];

    final now = DateTime.now();

    _demoOrders.addAll([
      OrderModel(
        id: demoOrderId,
        invoiceNumber: 'CF-8921',
        orderType: 'dine_in',
        tableId: 't3',
        tableNumber: 'Meja 03',
        cashierId: 'kasir_1',
        cashierName: 'Budi S.',
        status: 'pending',
        subtotalAmount: 69000,
        taxAmount: 6900,
        totalAmount: 75900,
        totalHpp: 28000,
        notes: 'Makanan tolong dikeluarkan bersamaan',
        createdAt: now.subtract(const Duration(minutes: 3)),
        items: demoItems,
        paymentMethod: 'qris',
      ),
      OrderModel(
        id: 'ord_demo_02',
        invoiceNumber: 'CF-8920',
        orderType: 'takeaway',
        cashierId: 'kasir_1',
        cashierName: 'Budi S.',
        status: 'selesai',
        subtotalAmount: 20000,
        taxAmount: 2000,
        totalAmount: 22000,
        totalHpp: 10500,
        createdAt: now.subtract(const Duration(minutes: 28)),
        paymentMethod: 'cash',
        items: [
          OrderItemModel(
            id: 'item_demo_02_1',
            orderId: 'ord_demo_02',
            productId: 'p1',
            productName: 'COFFI Aren',
            quantity: 1,
            unitPrice: 22000,
            hpp: 10500,
            subtotal: 22000,
            isCompleted: true,
          ),
        ],
      ),
      OrderModel(
        id: 'ord_demo_03',
        invoiceNumber: 'CF-8919',
        orderType: 'takeaway',
        cashierId: 'admin_1',
        cashierName: 'Admin',
        status: 'dibatalkan',
        subtotalAmount: 45455,
        taxAmount: 4545,
        totalAmount: 50000,
        totalHpp: 20000,
        notes: 'Kesalahan Input',
        createdAt: now.subtract(const Duration(minutes: 55)),
        paymentMethod: 'cash',
        items: [
          OrderItemModel(
            id: 'item_demo_03_1',
            orderId: 'ord_demo_03',
            productId: 'p_croissant',
            productName: 'Almond Croissant',
            quantity: 2,
            unitPrice: 25000,
            hpp: 10000,
            subtotal: 50000,
          ),
        ],
      ),
      OrderModel(
        id: 'ord_demo_04',
        invoiceNumber: 'CF-8918',
        orderType: 'dine_in',
        tableNumber: 'Meja 01',
        cashierId: 'kasir_2',
        cashierName: 'Siti Aminah',
        status: 'selesai',
        subtotalAmount: 95000,
        taxAmount: 9500,
        totalAmount: 104500,
        totalHpp: 36000,
        createdAt: now.subtract(const Duration(hours: 2, minutes: 15)),
        paymentMethod: 'qris',
        items: [
          OrderItemModel(
            id: 'item_demo_04_1',
            orderId: 'ord_demo_04',
            productId: 'p4',
            productName: 'Matcha Zen Latte',
            quantity: 1,
            unitPrice: 38000,
            hpp: 14000,
            subtotal: 38000,
            isCompleted: true,
          ),
          OrderItemModel(
            id: 'item_demo_04_2',
            orderId: 'ord_demo_04',
            productId: 'p3',
            productName: 'Cafe Latte',
            quantity: 1,
            unitPrice: 32000,
            hpp: 12000,
            subtotal: 32000,
            isCompleted: true,
          ),
          OrderItemModel(
            id: 'item_demo_04_3',
            orderId: 'ord_demo_04',
            productId: 'p_croissant',
            productName: 'Almond Croissant',
            quantity: 1,
            unitPrice: 25000,
            hpp: 10000,
            subtotal: 25000,
            isCompleted: true,
          ),
        ],
      ),
    ]);

    _demoStockMovements.addAll([
      StockMovementModel(
        id: 'sm_demo_01',
        productId: 'p1',
        productName: 'COFFI Aren',
        type: 'out',
        quantity: -2,
        stockBefore: 37,
        stockAfter: 35,
        referenceId: demoOrderId,
        notes: 'Penjualan',
        actorId: 'kasir_1',
        actorName: 'Siti Rahma',
        createdAt: now.subtract(const Duration(minutes: 12)),
      ),
      StockMovementModel(
        id: 'sm_demo_02',
        productId: 'p3',
        productName: 'Cafe Latte',
        type: 'in',
        quantity: 10,
        stockBefore: 15,
        stockAfter: 25,
        notes: 'Restock',
        actorId: 'admin_1',
        actorName: 'Ronald (Owner)',
        createdAt: now.subtract(const Duration(hours: 2, minutes: 10)),
      ),
      StockMovementModel(
        id: 'sm_demo_03',
        productId: 'p2',
        productName: 'Iced Americano',
        type: 'out',
        quantity: -5,
        stockBefore: 45,
        stockAfter: 40,
        notes: 'Pemakaian',
        actorId: 'kasir_1',
        actorName: 'Siti Rahma',
        createdAt: now.subtract(const Duration(days: 1, hours: 3)),
      ),
      StockMovementModel(
        id: 'sm_demo_04',
        productId: 'p_croissant',
        productName: 'Almond Croissant',
        type: 'adjustment',
        quantity: -3,
        stockBefore: 28,
        stockAfter: 25,
        notes: 'Opname: Stock Opname',
        actorId: 'admin_1',
        actorName: 'Ronald (Owner)',
        createdAt: now.subtract(const Duration(days: 1, hours: 5)),
      ),
    ]);

    // Mark Meja 03 as occupied
    final m3Index = _demoTables.indexWhere((t) => t.id == 't3');
    if (m3Index != -1) {
      _demoTables[m3Index] = _demoTables[m3Index].copyWith(
        status: 'occupied',
        currentOrderId: demoOrderId,
      );
    }
  }
}
