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
  bool _realtimeAndTimerStarted = false;
  Future<bool>? _ensureConnectedInFlight;
  bool _isSyncInProgress = false;
  bool _ordersUseLegacySchema = false;
  bool _shiftsTableAvailable = true;
  String? _lastOrderError;
  Timer? _autoSyncTimer;
  final LocalSyncStore _syncStore = LocalSyncStore.instance;

  @visibleForTesting
  Future<List<OrderModel>> Function()? remoteOrdersOverrideForTest;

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

  String? get currentAuthUserId =>
      isConnected ? _client?.auth.currentUser?.id : null;

  final Map<String, String> _profileUuidByEmail = {};

  Future<String?> _resolveRemoteCustomerUuid({
    String? explicitCustomerId,
    String? customerEmail,
  }) async {
    if (_isValidUuid(explicitCustomerId)) {
      return explicitCustomerId!.trim();
    }
    if (!isConnected) return null;
    final authUid = _client?.auth.currentUser?.id;
    if (_isValidUuid(authUid)) {
      return authUid!.trim();
    }
    final cleanEmail = customerEmail?.trim().toLowerCase();
    if (cleanEmail != null &&
        cleanEmail.isNotEmpty &&
        cleanEmail != 'guest@coffi.com') {
      final cached = _profileUuidByEmail[cleanEmail];
      if (_isValidUuid(cached)) return cached;
      try {
        final row = await client
            .from('profiles')
            .select('id')
            .eq('email', cleanEmail)
            .maybeSingle();
        final resolvedId = row?['id']?.toString();
        if (_isValidUuid(resolvedId)) {
          _profileUuidByEmail[cleanEmail] = resolvedId!;
          return resolvedId;
        }
      } catch (_) {}
    }
    return null;
  }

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
        await AuthService.instance.initAuthListenerAndRestore();
        _setupRealtimeSubscriptions();
        _realtimeAndTimerStarted = true;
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

  /// Ensures Supabase is initialized and reachable via a lightweight probe query
  /// so a slow/failed startup does not permanently trap [isConnected] as false.
  Future<bool> ensureConnected({
    bool forceProbe = false,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    if (_isFlutterTest) return isConnected;
    if (!forceProbe && isConnected) return true;

    final existing = _ensureConnectedInFlight;
    if (existing != null) {
      return await existing;
    }

    final future = _runEnsureConnected(timeout);
    _ensureConnectedInFlight = future;
    try {
      return await future;
    } finally {
      if (identical(_ensureConnectedInFlight, future)) {
        _ensureConnectedInFlight = null;
      }
    }
  }

  Future<bool> _runEnsureConnected(Duration timeout) async {
    if (!SupabaseConfig.isConfigured()) {
      await SupabaseConfig.loadSavedConfig();
    }
    if (!SupabaseConfig.isConfigured()) {
      return false;
    }

    if (_client == null) {
      try {
        _client = Supabase.instance.client;
      } catch (_) {
        try {
          await Supabase.initialize(
            url: SupabaseConfig.supabaseUrl,
            anonKey: SupabaseConfig.supabaseAnonKey,
          ).timeout(timeout);
          _client = Supabase.instance.client;
        } catch (e) {
          try {
            _client = Supabase.instance.client;
          } catch (_) {
            debugPrint('Supabase ensureConnected init failed: $e');
            return false;
          }
        }
      }
    }

    final sbClient = _client;
    if (sbClient == null) return false;

    try {
      await sbClient.from('products').select('id').limit(1).timeout(timeout);
    } catch (e) {
      if (_isOfflineNetworkError(e)) {
        debugPrint('Supabase ensureConnected probe offline: $e');
        return false;
      }
    }

    _isInitialized = true;
    if (!_realtimeAndTimerStarted) {
      _realtimeAndTimerStarted = true;
      _setupRealtimeSubscriptions();
      _startAutoSyncTimer();
    }
    return true;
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

  bool _isPullingOrders = false;
  int? _ordersMutationEpoch;
  Future<List<OrderModel>>? _inFlightOrdersFetch;
  String? _localDailyQueueDateCode;
  int? _localDailyQueueLastSeq;

  int get _currentOrdersMutationEpoch => _ordersMutationEpoch ?? 0;

  void _bumpOrdersMutationEpoch() {
    _ordersMutationEpoch = _currentOrdersMutationEpoch + 1;
  }

  void _startAutoSyncTimer() {
    if (_isFlutterTest) return;
    _autoSyncTimer?.cancel();
    _autoSyncTimer = Timer.periodic(const Duration(seconds: 15), (_) async {
      if (!isConnected) return;
      await syncPendingData();
      if (!_isPullingOrders && AuthService.instance.currentProfile != null) {
        _isPullingOrders = true;
        try {
          final profile = AuthService.instance.currentProfile;
          await fetchOrders(
            filterCustomerId: profile?.id,
            filterCustomerName: profile?.fullName,
          );
        } finally {
          _isPullingOrders = false;
        }
      }
    });
  }

  Future<void> refreshRealtimeSubscriptions() async {
    if (_isFlutterTest || !isConnected || _client == null) return;
    try {
      await _client!.removeAllChannels().timeout(const Duration(seconds: 3));
    } catch (_) {}
    _setupRealtimeSubscriptions();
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
            callback: (payload) async {
              if (payload.eventType == PostgresChangeEvent.delete) {
                final deletedId = payload.oldRecord['id']?.toString() ?? '';
                if (deletedId.isNotEmpty) {
                  await _syncStore.deleteSyncedOrderById(deletedId);
                  final stillUnsynced =
                      _syncStore.getOrderById(deletedId)?.isSynced == 0;
                  if (!stillUnsynced) {
                    _localFallbackOrders.removeWhere((o) => o.id == deletedId);
                  }
                  _ordersStreamController.add(_collectMergedLocalOrders());
                }
                await fetchOrders();
                return;
              }

              final newRecord = payload.newRecord;
              final oid = newRecord['id']?.toString() ?? '';
              final previousCachedOrder = oid.isNotEmpty
                  ? _syncStore.getOrderById(oid)
                  : null;
              final previousCachedStatus =
                  previousCachedOrder?.normalizedStatus ?? '';

              // Preserve cached items & payment metadata immediately when UPDATE payload arrives
              if (payload.eventType == PostgresChangeEvent.update &&
                  oid.isNotEmpty) {
                if (previousCachedOrder != null &&
                    previousCachedOrder.isSynced == 1) {
                  var patched = OrderModel.fromMap(
                    newRecord,
                    items: LocalSyncStore.sortOrderItems(
                      previousCachedOrder.items,
                    ),
                    paymentMethod: previousCachedOrder.paymentMethod,
                    paymentStatus: previousCachedOrder.paymentStatus,
                    midtransOrderId: previousCachedOrder.midtransOrderId,
                    paymentReference: previousCachedOrder.paymentReference,
                    paidAt: previousCachedOrder.paidAt,
                  );
                  if (patched.isPaymentPaid && patched.isWaitingValidation) {
                    patched = patched.copyWith(status: OrderStatuses.processing);
                  }
                  await _syncStore.upsertOrder(
                    patched,
                    isSynced: 1,
                    preserveItemSyncFlags: true,
                  );
                  _ordersStreamController.add(_collectMergedLocalOrders());
                }
              }

              // Re-fetch full orders + order_items relation cleanly
              await fetchOrders();

              if (payload.eventType == PostgresChangeEvent.insert) {
                final fullOrder =
                    _syncStore.getOrderById(oid) ??
                    OrderModel.fromMap(newRecord);
                // Only alert Kitchen KDS when the order is already validated (e.g. POS walk-in),
                // never for unvalidated `menunggu_validasi` orders.
                if (fullOrder.isPending || fullOrder.isProcessing) {
                  _newOrderAlertController.add(fullOrder);
                }
              } else if (payload.eventType == PostgresChangeEvent.update) {
                final oldPayloadStatus = OrderStatuses.normalize(
                  payload.oldRecord['status']?.toString(),
                );
                final wasWaitingValidation =
                    oldPayloadStatus == OrderStatuses.waitingValidation ||
                    previousCachedStatus == OrderStatuses.waitingValidation;
                final fullOrder =
                    _syncStore.getOrderById(oid) ??
                    OrderModel.fromMap(newRecord);
                if (wasWaitingValidation &&
                    (fullOrder.isPending || fullOrder.isProcessing)) {
                  _newOrderAlertController.add(fullOrder);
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
            callback: (payload) async {
              if (payload.eventType == PostgresChangeEvent.delete) {
                final deletedItemId = payload.oldRecord['id']?.toString() ?? '';
                final parentOrderId = payload.oldRecord['order_id']?.toString();
                if (deletedItemId.isNotEmpty) {
                  await _syncStore.deleteSyncedOrderItemById(
                    deletedItemId,
                    orderId: parentOrderId,
                  );
                  _ordersStreamController.add(_collectMergedLocalOrders());
                }
                await fetchOrders();
                return;
              }
              if (payload.eventType == PostgresChangeEvent.update) {
                final itemId = payload.newRecord['id']?.toString() ?? '';
                final orderId = payload.newRecord['order_id']?.toString() ?? '';
                final rawCompleted = payload.newRecord['is_completed'];
                if (itemId.isNotEmpty &&
                    orderId.isNotEmpty &&
                    rawCompleted is bool) {
                  final changed = await _syncStore.updateOrderItemCompleted(
                    orderId,
                    itemId,
                    rawCompleted,
                    isSynced: 1,
                    onlyIfClean: true,
                  );
                  if (changed) {
                    _ordersStreamController.add(_collectMergedLocalOrders());
                  }
                  return;
                }
              }
              await fetchOrders();
            },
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

  static const Duration _syncTimeout = Duration(seconds: 12);

  void _logSupabaseError(String contextTag, Object error) {
    if (error is PostgrestException) {
      debugPrint(
        '[$contextTag] PostgrestException: message=${error.message} | '
        'details=${error.details} | hint=${error.hint} | code=${error.code}',
      );
    } else {
      debugPrint('[$contextTag] Error: $error');
    }
  }

  bool _isMissingColumnError(Object error) {
    final msg =
        (error is PostgrestException
                ? '${error.code ?? ''} ${error.message} ${error.details ?? ''}'
                : error.toString())
            .toLowerCase();
    return msg.contains('42703') ||
        msg.contains('pgrst204') ||
        (msg.contains('column') && msg.contains('does not exist')) ||
        msg.contains('could not find');
  }

  @visibleForTesting
  static String? extractMissingColumnName(Object error) {
    final text = error is PostgrestException
        ? '${error.message} ${error.details ?? ''} ${error.hint ?? ''}'
        : error.toString();
    final pgrstMatch = RegExp(
      r"Could not find the '([^']+)' column",
      caseSensitive: false,
    ).firstMatch(text);
    if (pgrstMatch != null) {
      return pgrstMatch.group(1)?.trim();
    }
    final pgMatch = RegExp(
      r'column\s+(?:"?[a-zA-Z0-9_]+"?\.)?"?([a-zA-Z0-9_]+)"?\s+does not exist',
      caseSensitive: false,
    ).firstMatch(text);
    return pgMatch?.group(1)?.trim();
  }

  Future<void> _upsertResilient({
    required String table,
    required Object payload,
    required String logTag,
    Duration? timeout,
  }) async {
    final effectiveTimeout = timeout ?? _syncTimeout;
    final bool isBatch = payload is List;
    final List<Map<String, dynamic>> rows = isBatch
        ? payload.map((e) => Map<String, dynamic>.from(e as Map)).toList()
        : [Map<String, dynamic>.from(payload as Map)];
    if (rows.isEmpty) return;

    final strippedCols = <String>{};
    for (int attempt = 0; attempt < 8; attempt++) {
      try {
        final Object body = isBatch ? rows : rows.first;
        await client.from(table).upsert(body).timeout(effectiveTimeout);
        return;
      } catch (e) {
        _logSupabaseError('$logTag (attempt#${attempt + 1})', e);
        if (_isMissingColumnError(e)) {
          final missingCol = extractMissingColumnName(e);
          if (missingCol != null &&
              missingCol.isNotEmpty &&
              strippedCols.add(missingCol)) {
            for (final row in rows) {
              row.remove(missingCol);
            }
            if (rows.every((r) => r.isNotEmpty)) {
              continue;
            }
          }
        }
        if (e is PostgrestException && e.code == '23503') {
          final detail = '${e.message} ${e.details ?? ''}'.toLowerCase();
          bool clearedFk = false;
          for (final fkCol in [
            'customer_id',
            'cashier_id',
            'table_id',
            'product_id',
          ]) {
            if (detail.contains(fkCol) && rows.any((r) => r[fkCol] != null)) {
              for (final row in rows) {
                row[fkCol] = null;
              }
              clearedFk = true;
            }
          }
          if (clearedFk) continue;
        }
        rethrow;
      }
    }
  }

  Future<void> upsertProfileResilient(
    Map<String, dynamic> profileMap, {
    Duration? timeout,
  }) async {
    if (!isConnected) return;
    final rawRole = profileMap['role']?.toString().toLowerCase().trim() ?? '';
    final isCustomerRole =
        rawRole == 'user' || rawRole == 'customer' || rawRole == 'pelanggan';

    final roleCandidates = isCustomerRole
        ? <String>[
            rawRole,
            if (rawRole != 'customer') 'customer',
            if (rawRole != 'user') 'user',
            if (rawRole != 'pelanggan') 'pelanggan',
          ]
        : <String>[rawRole];

    for (int i = 0; i < roleCandidates.length; i++) {
      final candidateMap = Map<String, dynamic>.from(profileMap)
        ..['role'] = roleCandidates[i];
      try {
        await _upsertResilient(
          table: 'profiles',
          payload: candidateMap,
          logTag: 'upsertProfile (${profileMap['id']}, role=${roleCandidates[i]})',
          timeout: timeout,
        );
        return;
      } catch (e) {
        final msg = e.toString().toLowerCase();
        final isRoleConstraintError =
            (e is PostgrestException &&
                (e.code == '23514' || e.code == '22P02')) ||
            msg.contains('profiles_role_check');
        if (isRoleConstraintError && i + 1 < roleCandidates.length) {
          debugPrint(
            'upsertProfileResilient: role "${roleCandidates[i]}" ditolak constraint, mencoba "${roleCandidates[i + 1]}"...',
          );
          continue;
        }
        rethrow;
      }
    }
  }

  String _formatSupabaseError(Object error) {
    if (error is TimeoutException) {
      return 'Koneksi ke cloud timeout — tekan Coba Lagi.';
    }
    if (error is PostgrestException) {
      final code = (error.code != null && error.code!.trim().isNotEmpty)
          ? ' [${error.code!.trim()}]'
          : '';
      final message = error.message.trim();
      if (error.code == '42501') {
        return 'Ditolak RLS$code: ${message.isEmpty ? 'izin akses kurang' : message}';
      }
      if (error.code == '23503') {
        return 'Relasi data tidak valid$code: $message';
      }
      return '$message$code';
    }
    return error.toString().replaceFirst('Bad state: ', '').trim();
  }

  /// Upserts [payloads] against [table], retrying alternative payload shapes
  /// ONLY when Supabase reports a missing column (`42703` / `PGRST204`), while
  /// always logging full `PostgrestException` details and immediately surfacing
  /// RLS, FK, constraint, or timeout failures.
  Future<void> _upsertWithColumnFallbacks({
    required String table,
    required List<Map<String, dynamic>> payloads,
    required String logTag,
  }) async {
    for (int i = 0; i < payloads.length; i++) {
      try {
        await client.from(table).upsert(payloads[i]).timeout(_syncTimeout);
        return;
      } catch (e) {
        _logSupabaseError('$logTag (schema#${i + 1})', e);
        final hasNext = i + 1 < payloads.length;
        if (hasNext && _isMissingColumnError(e)) {
          continue;
        }
        rethrow;
      }
    }
  }

  /// Pushes all dirty (`is_synced == 0`) local records across `products`,
  /// `orders`, `order_items`, `payments`, `stock_movements`, and `shifts`
  /// to Supabase and marks them `is_synced = 1` upon success.
  Future<int> syncPendingData({bool reportOfflineAsError = false}) async {
    await _syncStore.ensureLoaded();
    if (_isSyncInProgress) {
      return 0;
    }
    if (!isConnected) {
      if (reportOfflineAsError && _syncStore.statusNotifier.value.hasPending) {
        _syncStore.setSyncState(
          isSyncing: false,
          lastError: 'Perangkat offline — hubungkan internet lalu Coba Lagi.',
        );
      }
      return 0;
    }

    final snapshotBefore = _syncStore.statusNotifier.value;
    if (!snapshotBefore.hasPending) {
      return 0;
    }

    _isSyncInProgress = true;
    _syncStore.setSyncState(isSyncing: true, clearError: true);
    int pushedCount = 0;
    int failedCount = 0;
    String? firstSyncError;

    void recordFailure(String tag, Object error) {
      failedCount++;
      _logSupabaseError(tag, error);
      firstSyncError ??= _formatSupabaseError(error);
    }

    try {
      // 1. Pending product deletes & upserts
      for (final deletedId in _syncStore.getPendingDeletedProductIds()) {
        try {
          if (_isValidUuid(deletedId)) {
            await client
                .from('products')
                .delete()
                .eq('id', deletedId)
                .timeout(_syncTimeout);
          }
          await _syncStore.markProductDeleteSynced(deletedId);
          pushedCount++;
        } catch (e) {
          recordFailure('sync deleteProduct ($deletedId)', e);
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
          recordFailure('sync product (${product.id})', e);
        }
      }

      // 2. Pending orders (+ order_items & payments)
      for (final order in _syncStore.getUnsyncedOrders()) {
        try {
          final pay = _syncStore.getPaymentForOrder(order.id);
          await _pushOrderToSupabase(order, pay).timeout(_syncTimeout);
          await _syncStore.markOrderAndChildrenSynced(order.id);
          _localFallbackOrders.removeWhere((o) => o.id == order.id);
          pushedCount++;
        } catch (e) {
          recordFailure('sync order (${order.id})', e);
        }
      }

      // 3. Pending standalone order_item updates (e.g. Dapur offline checklist)
      for (final item in _syncStore.getUnsyncedOrderItems()) {
        try {
          if (_isValidUuid(item.id)) {
            await client
                .from('order_items')
                .update({'is_completed': item.isCompleted})
                .eq('id', item.id)
                .timeout(_syncTimeout);
          }
          await _syncStore.markOrderItemSynced(item.orderId, item.id);
          pushedCount++;
        } catch (e) {
          recordFailure('sync order_item (${item.id})', e);
        }
      }

      // 4. Pending standalone payment updates
      for (final payment in _syncStore.getUnsyncedPayments()) {
        if (!_isValidUuid(payment.orderId)) {
          await _syncStore.markPaymentSynced(payment.id);
          continue;
        }
        try {
          await _upsertPaymentRemote(payment).timeout(_syncTimeout);
          await _syncStore.markPaymentSynced(payment.id);
          pushedCount++;
        } catch (e) {
          recordFailure('sync payment (${payment.id})', e);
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
          recordFailure('sync stock_movement (${movement.id})', e);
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
                )
                .timeout(_syncTimeout);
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
            recordFailure('sync shift (${shift.id})', e);
          }
        }
      }

      if (await StoreSettingsService.instance.syncIfPending()) {
        pushedCount++;
      }

      final hasRemainingPending = _syncStore.statusNotifier.value.hasPending;
      if (firstSyncError != null || failedCount > 0) {
        _syncStore.setSyncState(
          isSyncing: false,
          lastError:
              firstSyncError ?? '$failedCount data gagal dikirim ke cloud.',
        );
      } else if (hasRemainingPending) {
        _syncStore.setSyncState(
          isSyncing: false,
          lastError: 'Sebagian antrean lokal belum tersinkron ke cloud.',
        );
      } else {
        _syncStore.setSyncState(
          isSyncing: false,
          lastSyncedAt: DateTime.now(),
          clearError: true,
        );
      }

      if (pushedCount > 0) {
        try {
          await Future.wait([
            fetchProducts(),
            fetchStockMovements(),
            fetchOrders(),
          ]).timeout(const Duration(seconds: 15));
        } catch (pullErr) {
          _logSupabaseError('syncPendingData post-push refresh', pullErr);
        }
      }
      return pushedCount;
    } catch (e) {
      if (await StoreSettingsService.instance.syncIfPending()) {
        pushedCount++;
      }

      _logSupabaseError('syncPendingData fatal', e);
      _syncStore.setSyncState(
        isSyncing: false,
        lastError: _formatSupabaseError(e),
      );
      return pushedCount;
    } finally {
      _isSyncInProgress = false;
      if (_syncStore.statusNotifier.value.isSyncing) {
        _syncStore.setSyncState(isSyncing: false);
      }
    }
  }

  // =========================================================================
  // CATEGORIES
  // =========================================================================

  List<CategoryModel> fetchCategoriesOfflineSafe() =>
      List.from(_demoCategories);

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
        if (list.isNotEmpty) {
          _demoCategories
            ..clear()
            ..addAll(list);
        }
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
    final stdWithUnit = Map<String, dynamic>.from(
      product.toStandardSupabaseMap(includeUnit: true),
    );
    if (!_isValidUuid(stdWithUnit['category_id'])) {
      stdWithUnit['category_id'] = null;
    }

    final stdPayload = Map<String, dynamic>.from(
      product.toStandardSupabaseMap(includeUnit: false),
    );
    if (!_isValidUuid(stdPayload['category_id'])) {
      stdPayload['category_id'] = null;
    }

    final altPayload = Map<String, dynamic>.from(product.toMap());
    if (!_isValidUuid(altPayload['category_id'])) {
      altPayload['category_id'] = null;
    }
    altPayload['unit'] = product.displayUnit;

    await _upsertWithColumnFallbacks(
      table: 'products',
      logTag: 'upsertProduct (${product.id})',
      payloads: [stdWithUnit, stdPayload, altPayload],
    );
  }

  Future<List<ProductModel>> fetchProducts() async {
    await _ensureBarcodeCacheLoaded();
    await _syncStore.ensureLoaded();
    if (isConnected) {
      try {
        final data = await client
            .from('products')
            .select()
            .order('name', ascending: true)
            .timeout(_syncTimeout);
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
        _logSupabaseError('fetchProducts', e);
      }
    }
    final demoList = await fetchProductsOfflineSafe();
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
    final previousProduct = index != -1 ? _demoProducts[index] : null;
    if (index != -1) {
      final updated = _demoProducts[index].copyWith(
        isActive: !isSoldOut,
        isSynced: 0,
        updatedAt: DateTime.now(),
      );
      _demoProducts[index] = updated;
      _demoProducts.sort((a, b) {
        final nameCmp = a.name.toLowerCase().compareTo(b.name.toLowerCase());
        return nameCmp != 0 ? nameCmp : a.id.compareTo(b.id);
      });
      await _syncStore.upsertProduct(updated, isSynced: 0);
      _productsStreamController.add(
        _mergeCachedBarcodes(List.from(_demoProducts)),
      );
    }

    if (isConnected && _isValidUuid(productId)) {
      try {
        final rows = await client
            .from('products')
            .update({'is_active': !isSoldOut})
            .eq('id', productId)
            .select('id, is_active')
            .timeout(_syncTimeout);
        if ((rows as List).isEmpty) {
          throw StateError(
            'Perubahan status menu ditolak RLS Supabase (0 baris diperbarui).',
          );
        }
        await _syncStore.markProductSynced(productId);
        final syncedIdx = _demoProducts.indexWhere((p) => p.id == productId);
        if (syncedIdx != -1) {
          _demoProducts[syncedIdx] = _demoProducts[syncedIdx].copyWith(
            isSynced: 1,
          );
        }
        return true;
      } catch (e) {
        debugPrint('Error toggleProductSoldOut: $e');
        if (_isOfflineNetworkError(e)) {
          return index != -1;
        }
        if (previousProduct != null) {
          final rbIdx = _demoProducts.indexWhere((p) => p.id == productId);
          if (rbIdx != -1) {
            _demoProducts[rbIdx] = previousProduct;
          }
          await _syncStore.upsertProduct(
            previousProduct,
            isSynced: previousProduct.isSynced,
          );
          _productsStreamController.add(
            _mergeCachedBarcodes(List.from(_demoProducts)),
          );
        }
        return false;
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

    Map<String, dynamic> prepare(Map<String, dynamic> source) {
      return Map<String, dynamic>.from(source)
        ..['created_by'] = validActor
        ..['reference_id'] = validRef
        ..remove('movement_type');
    }

    // order_id has an FK to orders; only link it if the order exists remotely
    // (otherwise the order was deleted or hasn't synced, causing error 23503).
    String? orderIdForFk = movement.isOut ? validRef : null;
    if (orderIdForFk != null) {
      try {
        final found = await client
            .from('orders')
            .select('id')
            .eq('id', orderIdForFk)
            .limit(1)
            .timeout(_syncTimeout);
        if (found.isEmpty) orderIdForFk = null;
      } catch (_) {
        orderIdForFk = null;
      }
    }

    final extPayload = prepare(movement.toExtendedSupabaseMap())
      ..['actor_id'] = validActor
      ..['order_id'] = orderIdForFk;

    final stdPayload = prepare(movement.toMap());
    final coreStdPayload = Map<String, dynamic>.from(stdPayload)
      ..remove('product_name');
    final altPayload = prepare(movement.toAltSupabaseMap());

    await _upsertWithColumnFallbacks(
      table: 'stock_movements',
      logTag: 'upsertStockMovement (${movement.id})',
      payloads: [extPayload, stdPayload, coreStdPayload, altPayload],
    );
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
            .limit(1)
            .timeout(_syncTimeout);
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
                  .eq('id', existingId)
                  .timeout(_syncTimeout);
            } catch (actorErr) {
              _logSupabaseError(
                'upsertMovement dedup actor update ($existingId)',
                actorErr,
              );
            }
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
      } catch (dedupErr) {
        _logSupabaseError(
          'upsertMovement dedup check (${movement.id})',
          dedupErr,
        );
      }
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
          final prodRows = await client
              .from('products')
              .select('id, name')
              .timeout(_syncTimeout);
          for (final p in (prodRows as List)) {
            final pid = p['id']?.toString();
            final pname = p['name']?.toString();
            if (pid != null && pname != null && pname.isNotEmpty) {
              productNameById[pid] = pname;
            }
          }
        } catch (prodLookupErr) {
          _logSupabaseError(
            'fetchStockMovements products lookup',
            prodLookupErr,
          );
        }

        try {
          final profRows = await client
              .from('profiles')
              .select('id, full_name')
              .timeout(_syncTimeout);
          for (final p in (profRows as List)) {
            final uid = p['id']?.toString();
            final fname = p['full_name']?.toString();
            if (uid != null && fname != null && fname.isNotEmpty) {
              _actorNameCache[uid] = fname;
            }
          }
        } catch (profLookupErr) {
          _logSupabaseError(
            'fetchStockMovements profiles lookup',
            profLookupErr,
          );
        }

        List rawList;
        try {
          final joinedData = await client
              .from('stock_movements')
              .select('*, products(name)')
              .order('created_at', ascending: false)
              .limit(150)
              .timeout(_syncTimeout);
          rawList = joinedData as List;
        } catch (joinErr) {
          _logSupabaseError(
            'fetchStockMovements joined query fallback',
            joinErr,
          );
          final plainData = await client
              .from('stock_movements')
              .select()
              .order('created_at', ascending: false)
              .limit(150)
              .timeout(_syncTimeout);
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
        _logSupabaseError('fetchStockMovements', e);
      }
    }

    final result = await fetchStockMovementsOfflineSafe();
    _stockMovementsStreamController.add(result);
    return result;
  }

  /// Synchronizes product stock + corresponding `stock_movements` audit entry
  /// locally (`is_synced = 0`) first, then pushes to Supabase with `.select()`
  /// row-count verification so failed or RLS-rejected remote updates never
  /// falsely call `markProductSynced` or overwrite unsynced local additions.
  Future<bool> _applyLocalStockAdjustmentAndSync({
    required String productId,
    required int Function(int currentBefore) computeTargetStock,
    required int Function(int currentBefore, int targetAfter) computeQtyDelta,
    required String movementType,
    required String notes,
    int? currentStock,
    String? productName,
    String? actorId,
    String? actorName,
  }) async {
    await _syncStore.ensureLoaded();
    final previousLocal = _syncStore.getProductById(productId);
    final wasAlreadyDirty = previousLocal?.isSynced == 0;

    final demoIndex = _demoProducts.indexWhere((p) => p.id == productId);
    final baseProduct = demoIndex != -1
        ? _demoProducts[demoIndex]
        : previousLocal;

    int before = currentStock ?? baseProduct?.stock ?? 0;
    String resolvedName = productName ?? baseProduct?.name ?? 'Produk';
    final resolvedActorId = _resolveCurrentActorId(actorId);
    final resolvedActorName = _resolveCurrentActorName(
      actorName,
      resolvedActorId,
    );

    int after = computeTargetStock(before);
    int delta = computeQtyDelta(before, after);

    var movement = StockMovementModel(
      id: const Uuid().v4(),
      productId: productId,
      productName: resolvedName,
      type: movementType,
      quantity: delta,
      stockBefore: before,
      stockAfter: after,
      notes: notes,
      actorId: resolvedActorId,
      actorName: resolvedActorName,
      createdAt: DateTime.now(),
      isSynced: 0,
    );

    void updateLocalProduct({
      required int stockValue,
      required int syncedFlag,
    }) {
      if (demoIndex != -1) {
        _demoProducts[demoIndex] = _demoProducts[demoIndex].copyWith(
          stock: stockValue,
          isActive: stockValue > 0,
          isSynced: syncedFlag,
          updatedAt: DateTime.now(),
        );
      }
    }

    if (baseProduct != null) {
      final dirtyProduct = baseProduct.copyWith(
        stock: after,
        isActive: after > 0,
        isSynced: 0,
        updatedAt: DateTime.now(),
      );
      updateLocalProduct(stockValue: after, syncedFlag: 0);
      await _syncStore.upsertProduct(dirtyProduct, isSynced: 0);
    }

    _demoStockMovements.insert(0, movement);
    await _syncStore.upsertStockMovement(movement, isSynced: 0);
    _productsStreamController.add(await fetchProductsOfflineSafe());
    _stockMovementsStreamController.add(await fetchStockMovementsOfflineSafe());

    if (isConnected && _isValidUuid(productId)) {
      try {
        final existing = await client
            .from('products')
            .select()
            .eq('id', productId)
            .maybeSingle()
            .timeout(_syncTimeout);
        final usesCurrentStockCol =
            existing != null && existing.containsKey('current_stock');

        if (existing != null && !wasAlreadyDirty) {
          before =
              ((existing['stock'] ?? existing['current_stock']) as num?)
                  ?.toInt() ??
              before;
          resolvedName = existing['name']?.toString() ?? resolvedName;
          after = computeTargetStock(before);
          delta = computeQtyDelta(before, after);
          movement = movement.copyWith(
            productName: resolvedName,
            quantity: delta,
            stockBefore: before,
            stockAfter: after,
          );
          await _syncStore.upsertStockMovement(movement, isSynced: 0);
          final demoMoveIdx = _demoStockMovements.indexWhere(
            (m) => m.id == movement.id,
          );
          if (demoMoveIdx != -1) {
            _demoStockMovements[demoMoveIdx] = movement;
          }
          if (baseProduct != null) {
            final updatedDirty = baseProduct.copyWith(
              stock: after,
              isActive: after > 0,
              isSynced: 0,
              updatedAt: DateTime.now(),
            );
            updateLocalProduct(stockValue: after, syncedFlag: 0);
            await _syncStore.upsertProduct(updatedDirty, isSynced: 0);
          }
        }

        final updatedRows = await client
            .from('products')
            .update({
              usesCurrentStockCol ? 'current_stock' : 'stock': after,
              'is_active': after > 0,
            })
            .eq('id', productId)
            .select('id')
            .timeout(_syncTimeout);

        if ((updatedRows as List).isEmpty) {
          throw StateError(
            'Update stok produk ditolak RLS atau produk tidak ditemukan di cloud (0 baris diperbarui).',
          );
        }

        await _syncStore.markProductSynced(productId);
        updateLocalProduct(stockValue: after, syncedFlag: 1);

        try {
          await _upsertMovementPayload(movement);
          await _syncStore.markStockMovementSynced(movement.id);
          final demoMoveIdx = _demoStockMovements.indexWhere(
            (m) => m.id == movement.id,
          );
          if (demoMoveIdx != -1) {
            _demoStockMovements[demoMoveIdx] = movement.copyWith(isSynced: 1);
          }
          if (!_syncStore.statusNotifier.value.hasPending) {
            _syncStore.setSyncState(
              isSyncing: false,
              lastSyncedAt: DateTime.now(),
              clearError: true,
            );
          }
        } catch (moveErr) {
          _logSupabaseError('stock_movements push ($productId)', moveErr);
          _syncStore.setSyncState(
            isSyncing: false,
            lastError: _formatSupabaseError(moveErr),
          );
        }

        await fetchProducts();
        await fetchStockMovements();
        return true;
      } catch (e) {
        _logSupabaseError('stock adjustment push ($productId)', e);
        _syncStore.setSyncState(
          isSyncing: false,
          lastError: _formatSupabaseError(e),
        );
        return baseProduct != null;
      }
    }

    return baseProduct != null;
  }

  Future<List<ProductModel>> fetchProductsOfflineSafe() async {
    await _syncStore.ensureLoaded();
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
    combined.sort((a, b) {
      final nameCmp = a.name.toLowerCase().compareTo(b.name.toLowerCase());
      return nameCmp != 0 ? nameCmp : a.id.compareTo(b.id);
    });
    return _mergeCachedBarcodes(combined);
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
  }) {
    final trimmedNotes = (notes != null && notes.trim().isNotEmpty)
        ? notes.trim()
        : 'Restock masuk';
    return _applyLocalStockAdjustmentAndSync(
      productId: productId,
      computeTargetStock: (before) => before + addQuantity,
      computeQtyDelta: (_, __) => addQuantity,
      movementType: 'in',
      notes: trimmedNotes,
      currentStock: currentStock,
      productName: productName,
      actorId: actorId,
      actorName: actorName,
    );
  }

  Future<bool> stockOpname({
    required String productId,
    required int actualPhysicalStock,
    required String reason,
    int? currentStock,
    String? productName,
    String? actorId,
    String? actorName,
  }) {
    return _applyLocalStockAdjustmentAndSync(
      productId: productId,
      computeTargetStock: (_) => actualPhysicalStock,
      computeQtyDelta: (before, targetAfter) => targetAfter - before,
      movementType: 'adjustment',
      notes: 'Opname: $reason',
      currentStock: currentStock,
      productName: productName,
      actorId: actorId,
      actorName: actorName,
    );
  }

  Future<List<StockMovementModel>> fetchStockMovementsOfflineSafe() async {
    await _syncStore.ensureLoaded();
    final productNameById = <String, String>{
      for (final p in _demoProducts) p.id: p.name,
      for (final p in _syncStore.getCachedProducts()) p.id: p.name,
    };
    final map = <String, StockMovementModel>{};
    for (final m in _demoStockMovements) {
      map[m.id] = _enrichMovementNames(m, productNameById);
    }
    for (final m in _syncStore.getCachedStockMovements()) {
      map[m.id] = _enrichMovementNames(m, productNameById);
    }
    for (final m in _syncStore.getUnsyncedStockMovements()) {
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
    final primaryMap = Map<String, dynamic>.from(payment.toMap());
    try {
      await _upsertResilient(
        table: 'payments',
        payload: primaryMap,
        logTag: 'upsertPayment (${payment.id})',
      );
    } catch (e) {
      final msg = e.toString().toLowerCase();
      if (msg.contains('cashless') &&
          (msg.contains('22p02') ||
              msg.contains('enum') ||
              msg.contains('invalid input'))) {
        final normalizedPay = Map<String, dynamic>.from(payment.toMap())
          ..['payment_method'] = 'qris';
        await _upsertResilient(
          table: 'payments',
          payload: normalizedPay,
          logTag: 'upsertPayment-qris (${payment.id})',
        );
        return;
      }
      final livePaymentData = {
        'id': payment.id,
        'order_id': payment.orderId,
        'payment_method': payment.paymentMethod == 'cashless'
            ? 'qris'
            : payment.paymentMethod,
        'amount_paid': payment.amountPaid,
        'change_amount': payment.changeAmount,
        'payment_status': payment.paymentStatus,
        'created_at': payment.paidAt.toUtc().toIso8601String(),
      };
      await _upsertResilient(
        table: 'payments',
        payload: livePaymentData,
        logTag: 'upsertPayment-live (${payment.id})',
      );
    }
  }

  Future<void> _upsertOrderRowResilient({
    required Map<String, dynamic> payload,
    required OrderModel order,
    required String logTag,
  }) async {
    var working = Map<String, dynamic>.from(payload);
    for (int attempt = 0; attempt < 6; attempt++) {
      try {
        await _upsertResilient(
          table: 'orders',
          payload: working,
          logTag: '$logTag#${attempt + 1}',
        );
        return;
      } catch (err) {
        final msg = err.toString().toLowerCase();
        final isCustomerFkErr =
            (err is PostgrestException && err.code == '23503') ||
            (msg.contains('foreign key') && msg.contains('customer_id'));
        if (isCustomerFkErr && working['customer_id'] != null) {
          debugPrint(
            'Notice: $logTag customer_id FK failed (profile belum ada), retrying with customer_id=null',
          );
          working = Map<String, dynamic>.from(working)..['customer_id'] = null;
          continue;
        }

        final isDuplicateInvoice =
            (err is PostgrestException && err.code == '23505') &&
            (msg.contains('invoice_number') || msg.contains('order_number'));
        if (isDuplicateInvoice && attempt < 5) {
          final reallocated = await _allocateDailyQueueAndInvoice(
            DateTime.now(),
          );
          final nextQueue = reallocated.queueNumber;
          final nextInvoice = reallocated.invoiceNumber;
          debugPrint(
            'Notice: $logTag duplicate invoice_number detected, retrying with $nextInvoice (queue #$nextQueue)',
          );
          working = Map<String, dynamic>.from(working);
          if (working.containsKey('invoice_number')) {
            working['invoice_number'] = nextInvoice;
          }
          if (working.containsKey('order_number')) {
            working['order_number'] = nextInvoice;
          }
          if (working.containsKey('queue_number')) {
            working['queue_number'] = nextQueue;
          }
          final updatedOrder = order.copyWith(
            invoiceNumber: nextInvoice,
            queueNumber: nextQueue,
          );
          final fbIdx = _localFallbackOrders.indexWhere((o) => o.id == order.id);
          if (fbIdx != -1) {
            _localFallbackOrders[fbIdx] = updatedOrder;
          }
          await _syncStore.upsertOrder(updatedOrder, isSynced: 0);
          continue;
        }

        rethrow;
      }
    }
  }

  Future<void> _pushOrderToSupabase(
    OrderModel order,
    PaymentModel? payment,
  ) async {
    final resolvedCustomerUuid = await _resolveRemoteCustomerUuid(
      explicitCustomerId: order.customerId,
      customerEmail: AuthService.instance.currentProfile?.email,
    );
    final orderData = Map<String, dynamic>.from(order.toMap())
      ..remove('customer_phone')
      // Compatibility with the legacy live schema (columns missing on newer
      // schemas are stripped automatically by _upsertResilient).
      ..['order_number'] = order.invoiceNumber
      ..['subtotal'] = order.subtotalAmount
      ..['tax'] = order.taxAmount;
    if (!_isValidUuid(orderData['table_id'])) {
      orderData['table_id'] = null;
    }
    orderData['customer_id'] = resolvedCustomerUuid;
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
      if (_ordersUseLegacySchema) {
        throw PostgrestException(
          message: "Could not find the 'invoice_number' column of 'orders'",
          code: 'PGRST204',
        );
      }
      await _upsertOrderRowResilient(
        payload: orderData,
        order: order,
        logTag: 'pushOrder (${order.id})',
      );
      if (mappedItemsData.isNotEmpty) {
        await _upsertResilient(
          table: 'order_items',
          payload: mappedItemsData,
          logTag: 'pushOrderItems (${order.id})',
        );
      }
      if (payment != null) {
        await _upsertPaymentRemote(payment);
      }
    } catch (schemaErr) {
      final msg = schemaErr.toString().toLowerCase();
      final isLegacyOrderNumberSchema =
          (_isMissingColumnError(schemaErr) && msg.contains('invoice_number')) ||
          msg.contains('order_number');
      if (!isLegacyOrderNumberSchema) {
        rethrow;
      }
      usedLiveSchema = true;
      _ordersUseLegacySchema = true;
      debugPrint(
        'Notice: retrying pushOrder with live Supabase schema: $schemaErr',
      );
      final liveOrderData = {
        'id': order.id,
        'order_number': order.invoiceNumber,
        'order_type': order.orderType,
        'customer_id': ?resolvedCustomerUuid,
        'customer_name': order.customerName ?? 'Pelanggan',
        if (order.customerEmail != null &&
            order.customerEmail!.trim().isNotEmpty)
          'customer_email': order.customerEmail!.trim(),
        'status': order.status,
        'subtotal': order.subtotalAmount,
        'tax': order.taxAmount,
        'total_amount': order.totalAmount,
        'notes': order.notes,
        'created_at': order.createdAt.toUtc().toIso8601String(),
      };
      final liveItemsData = order.items
          .map(
            (e) => {
              'id': e.id,
              'order_id': order.id,
              'product_id': _isValidUuid(e.productId) ? e.productId : null,
              'product_name': e.productName,
              'quantity': e.quantity,
              'unit_price': e.unitPrice,
              'subtotal': e.subtotal,
            },
          )
          .toList();

      await _upsertOrderRowResilient(
        payload: liveOrderData,
        order: order,
        logTag: 'pushOrder-legacy (${order.id})',
      );
      if (liveItemsData.isNotEmpty) {
        await _upsertResilient(
          table: 'order_items',
          payload: liveItemsData,
          logTag: 'pushOrderItems-legacy (${order.id})',
        );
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

  /// Reconciles freshly fetched cloud orders with local storage:
  /// deletes `is_synced == 1` local orders (and their `order_items`/children)
  /// whose `id` is no longer in `cloudIds`, re-reads local cache, and emits.
  Future<List<OrderModel>> _reconcilePulledOrders(
    List<OrderModel> remoteOrders,
  ) async {
    final cloudIds = remoteOrders
        .map((e) => e.id.trim())
        .where((id) => id.isNotEmpty)
        .toSet();
    await _syncStore.mergeRemoteOrders(remoteOrders);

    // Prune fallback entries that now exist on cloud or are no longer pending (`is_synced == 0`)
    final unsyncedIds = _syncStore.getUnsyncedOrders().map((o) => o.id).toSet();
    _localFallbackOrders.removeWhere(
      (localOrder) =>
          cloudIds.contains(localOrder.id) ||
          !unsyncedIds.contains(localOrder.id),
    );

    final fullOrders = List<OrderModel>.from(_syncStore.getCachedOrders());
    for (final localOrder in _localFallbackOrders) {
      if (unsyncedIds.contains(localOrder.id) &&
          !fullOrders.any((o) => o.id == localOrder.id)) {
        fullOrders.add(localOrder);
      }
    }
    fullOrders.sort((a, b) => b.createdAt.compareTo(a.createdAt));

    _ordersStreamController.add(fullOrders);
    return fullOrders;
  }

  Future<List<OrderModel>> fetchOrders({
    String? filterCustomerId,
    String? filterCustomerName,
  }) async {
    if (_inFlightOrdersFetch != null && remoteOrdersOverrideForTest == null) {
      return await _inFlightOrdersFetch!;
    }
    final future = _fetchOrdersInternal(
      filterCustomerId: filterCustomerId,
      filterCustomerName: filterCustomerName,
    );
    if (remoteOrdersOverrideForTest == null) {
      _inFlightOrdersFetch = future;
    }
    try {
      return await future;
    } finally {
      if (identical(_inFlightOrdersFetch, future)) {
        _inFlightOrdersFetch = null;
      }
    }
  }

  Future<List<OrderModel>> _fetchOrdersInternal({
    String? filterCustomerId,
    String? filterCustomerName,
  }) async {
    await _syncStore.ensureLoaded();
    final startEpoch = _currentOrdersMutationEpoch;
    if (remoteOrdersOverrideForTest != null) {
      try {
        final remoteOrders = await remoteOrdersOverrideForTest!();
        return await _reconcilePulledOrders(remoteOrders);
      } catch (e) {
        debugPrint('Error fetchOrders (test override): $e');
        final offlineList = _collectMergedLocalOrders();
        _ordersStreamController.add(offlineList);
        return offlineList;
      }
    }
    if (isConnected) {
      try {
        dynamic ordersData;
        try {
          ordersData = await client
              .from('orders')
              .select('*, order_items(*)')
              .order('created_at', ascending: false)
              .limit(100);
        } catch (_) {
          ordersData = await client
              .from('orders')
              .select()
              .order('created_at', ascending: false)
              .limit(100);
        }

        final List<Map<String, dynamic>> orderRows = (ordersData as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        final seenOrderIds = orderRows
            .map((o) => o['id']?.toString())
            .whereType<String>()
            .toSet();

        final effectiveCustomerUuid = await _resolveRemoteCustomerUuid(
          explicitCustomerId: filterCustomerId,
          customerEmail: AuthService.instance.currentProfile?.email,
        );
        if (effectiveCustomerUuid != null) {
          try {
            dynamic userOrdersData;
            try {
              userOrdersData = await client
                  .from('orders')
                  .select('*, order_items(*)')
                  .eq('customer_id', effectiveCustomerUuid)
                  .order('created_at', ascending: false)
                  .limit(100);
            } catch (_) {
              userOrdersData = await client
                  .from('orders')
                  .select()
                  .eq('customer_id', effectiveCustomerUuid)
                  .order('created_at', ascending: false)
                  .limit(100);
            }
            for (final raw in (userOrdersData as List)) {
              final row = Map<String, dynamic>.from(raw as Map);
              final rid = row['id']?.toString();
              if (rid != null && rid.isNotEmpty && seenOrderIds.add(rid)) {
                orderRows.add(row);
              }
            }
          } catch (userPullErr) {
            debugPrint('Notice: user-scoped orders pull skipped: $userPullErr');
          }
        }

        final cleanProfileEmail =
            (AuthService.instance.currentProfile?.email ??
                    _client?.auth.currentUser?.email ??
                    '')
                .trim()
                .toLowerCase();
        if (cleanProfileEmail.contains('@') &&
            !cleanProfileEmail.endsWith('@coffi.com')) {
          try {
            dynamic emailOrdersData;
            try {
              emailOrdersData = await client
                  .from('orders')
                  .select('*, order_items(*)')
                  .eq('customer_email', cleanProfileEmail)
                  .order('created_at', ascending: false)
                  .limit(100);
            } catch (_) {
              emailOrdersData = await client
                  .from('orders')
                  .select()
                  .eq('customer_email', cleanProfileEmail)
                  .order('created_at', ascending: false)
                  .limit(100);
            }
            for (final raw in (emailOrdersData as List)) {
              final row = Map<String, dynamic>.from(raw as Map);
              final rid = row['id']?.toString();
              if (rid != null && rid.isNotEmpty && seenOrderIds.add(rid)) {
                orderRows.add(row);
              }
            }
          } catch (emailPullErr) {
            debugPrint('Notice: email-scoped orders pull skipped: $emailPullErr');
          }
        }

        final cleanFilterName = (filterCustomerName ?? '')
            .replaceAll(
              RegExp(r'\s*\((Pelanggan|Guest)\)\s*', caseSensitive: false),
              ' ',
            )
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
        final lowerName = cleanFilterName.toLowerCase();
        if (cleanFilterName.isNotEmpty &&
            lowerName != 'pelanggan' &&
            lowerName != 'tamu' &&
            lowerName != 'guest') {
          try {
            dynamic legacyNamedRows;
            try {
              legacyNamedRows = await client
                  .from('orders')
                  .select('*, order_items(*)')
                  .ilike('customer_name', '%$cleanFilterName%')
                  .order('created_at', ascending: false)
                  .limit(50);
            } catch (_) {
              legacyNamedRows = await client
                  .from('orders')
                  .select()
                  .ilike('customer_name', '%$cleanFilterName%')
                  .order('created_at', ascending: false)
                  .limit(50);
            }
            for (final raw in (legacyNamedRows as List)) {
              final row = Map<String, dynamic>.from(raw as Map);
              final rowCid = row['customer_id']?.toString();
              if (rowCid != null &&
                  rowCid.isNotEmpty &&
                  rowCid != effectiveCustomerUuid) {
                continue;
              }
              final rid = row['id']?.toString();
              if (rid != null && rid.isNotEmpty && seenOrderIds.add(rid)) {
                orderRows.add(row);
              }
            }
          } catch (namePullErr) {
            debugPrint(
              'Notice: name-fallback orders pull skipped: $namePullErr',
            );
          }
        }

        final orderIds = orderRows
            .map((o) => o['id']?.toString())
            .whereType<String>()
            .toList();

        final Map<String, String> paymentByOrderId = {};
        final Map<String, String> paymentStatusByOrderId = {};
        final Map<String, String> midtransOrderIdByOrderId = {};
        final Map<String, String> paymentRefByOrderId = {};
        final Map<String, DateTime> paidAtByOrderId = {};
        if (orderIds.isNotEmpty) {
          try {
            List<dynamic> paymentsData;
            try {
              paymentsData = await client
                  .from('payments')
                  .select(
                    'order_id, payment_method, payment_status, midtrans_order_id, reference_number, paid_at',
                  )
                  .inFilter('order_id', orderIds);
            } catch (_) {
              paymentsData = await client
                  .from('payments')
                  .select('order_id, payment_method, payment_status')
                  .inFilter('order_id', orderIds);
            }
            for (final p in paymentsData) {
              final oid = p['order_id']?.toString();
              if (oid == null || oid.isEmpty) continue;
              final method = p['payment_method']?.toString().toLowerCase();
              final pStatus = p['payment_status']?.toString().toLowerCase();
              final mtId = p['midtrans_order_id']?.toString();
              final refNum = p['reference_number']?.toString();
              final rawPaidAt = p['paid_at'];
              if (method != null && method.isNotEmpty) {
                paymentByOrderId[oid] = method;
              }
              if (pStatus != null && pStatus.isNotEmpty) {
                paymentStatusByOrderId[oid] = pStatus;
              }
              if (mtId != null && mtId.trim().isNotEmpty) {
                midtransOrderIdByOrderId[oid] = mtId.trim();
              }
              if (refNum != null && refNum.trim().isNotEmpty) {
                paymentRefByOrderId[oid] = refNum.trim();
              }
              if (rawPaidAt != null) {
                paidAtByOrderId[oid] = OrderModel.parseTimestampToLocal(
                  rawPaidAt,
                );
              }
            }
          } catch (payErr) {
            debugPrint('Notice: fetch payments in fetchOrders failed: $payErr');
          }
        }

        // Cache product names so live Supabase order_items (without product_name col) still display real names
        final Map<String, String> productNameById = {
          for (final p in _syncStore.getCachedProducts()) p.id: p.name,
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
        final List<String> missingItemsOrderIds = [];
        for (final row in orderRows) {
          final oid = row['id']?.toString() ?? '';
          final rawEmbedded = row['order_items'];
          if (rawEmbedded is List && rawEmbedded.isNotEmpty) {
            itemsByOrderId[oid] = rawEmbedded.whereType<Map>().map((raw) {
              final map = Map<String, dynamic>.from(raw);
              if (map['product_name'] == null ||
                  map['product_name'].toString().trim().isEmpty) {
                final pid = map['product_id']?.toString();
                if (pid != null && productNameById.containsKey(pid)) {
                  map['product_name'] = productNameById[pid];
                }
              }
              return OrderItemModel.fromMap(map);
            }).toList();
          } else if (oid.isNotEmpty) {
            missingItemsOrderIds.add(oid);
          }
        }

        if (missingItemsOrderIds.isNotEmpty) {
          try {
            final batchedItems = await client
                .from('order_items')
                .select()
                .inFilter('order_id', missingItemsOrderIds);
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
            for (final oid in missingItemsOrderIds) {
              try {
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
              } catch (_) {}
            }
          }
        }

        // Sort each order's items deterministically so toggling is_completed in Postgres
        // never causes menu items to jump positions in Dapur KDS.
        for (final entry in itemsByOrderId.entries) {
          itemsByOrderId[entry.key] = LocalSyncStore.sortOrderItems(entry.value);
        }

        // If a local order/checklist mutation occurred while this fetch was in-flight,
        // avoid emitting a stale snapshot that would bounce tickets or checkmarks back.
        if (_currentOrdersMutationEpoch != startEpoch) {
          final currentLocal = _collectMergedLocalOrders();
          return currentLocal;
        }

        final List<OrderModel> remoteOrders = orderRows.map((o) {
          final oid = o['id']?.toString() ?? '';
          final order = OrderModel.fromMap(
            o,
            items: itemsByOrderId[oid],
            paymentMethod: paymentByOrderId[oid],
            paymentStatus: paymentStatusByOrderId[oid],
            midtransOrderId: midtransOrderIdByOrderId[oid],
            paymentReference: paymentRefByOrderId[oid],
            paidAt: paidAtByOrderId[oid],
          );
          if (order.isPaymentPaid && order.isWaitingValidation) {
            return order.copyWith(status: OrderStatuses.processing);
          }
          return order;
        }).toList();

        return await _reconcilePulledOrders(remoteOrders);
      } catch (e) {
        debugPrint('Error fetchOrders: $e');
      }
    }

    final offlineList = _collectMergedLocalOrders();
    _ordersStreamController.add(offlineList);
    return offlineList;
  }

  /// Allocates a strictly sequential daily queue number (#01, #02, #03...)
  /// that automatically resets back to #01 every day (WIB / Asia/Jakarta).
  Future<({int queueNumber, String invoiceNumber})>
  _allocateDailyQueueAndInvoice(DateTime now) async {
    final wibNow = now.toUtc().add(const Duration(hours: 7));
    final localDateCode =
        '${wibNow.year}${wibNow.month.toString().padLeft(2, '0')}${wibNow.day.toString().padLeft(2, '0')}';
    final wibYmd =
        '${wibNow.year}-${wibNow.month.toString().padLeft(2, '0')}-${wibNow.day.toString().padLeft(2, '0')}';

    if (_localDailyQueueDateCode != localDateCode) {
      _localDailyQueueDateCode = localDateCode;
      _localDailyQueueLastSeq = 0;
    }

    int parseSeqFromInvoice(String invoice, String prefix) {
      if (!invoice.startsWith(prefix)) return 0;
      final tail = int.tryParse(invoice.substring(prefix.length));
      if (tail != null && tail > 0 && tail < 5000) return tail;
      return 0;
    }

    ({int queueNumber, String invoiceNumber}) finalizeAllocation(
      int candidateQueue,
      String dateCode,
    ) {
      if (_localDailyQueueDateCode != dateCode) {
        _localDailyQueueDateCode = dateCode;
        _localDailyQueueLastSeq = 0;
      }
      final prevSeq = _localDailyQueueLastSeq ?? 0;
      final safeQueue = candidateQueue > prevSeq ? candidateQueue : prevSeq + 1;
      _localDailyQueueLastSeq = safeQueue;
      return (
        queueNumber: safeQueue,
        invoiceNumber: 'INV/$dateCode/${safeQueue.toString().padLeft(4, '0')}',
      );
    }

    if (isConnected) {
      // 1. Prefer atomic PostgreSQL SECURITY DEFINER RPC (resets daily at 00:00 WIB)
      try {
        final rpcRes = await client
            .rpc('next_daily_queue_number')
            .timeout(const Duration(seconds: 5));
        final row = rpcRes is List && rpcRes.isNotEmpty
            ? Map<String, dynamic>.from(rpcRes.first as Map)
            : (rpcRes is Map ? Map<String, dynamic>.from(rpcRes) : null);
        final q = (row?['queue_number'] as num?)?.toInt();
        final dc = row?['date_code']?.toString() ?? localDateCode;
        if (q != null && q > 0) {
          return finalizeAllocation(q, dc);
        }
      } catch (rpcErr) {
        debugPrint('Notice: next_daily_queue_number RPC skipped: $rpcErr');
      }

      // 2. Fallback via Edge Function (service role counts all orders created today in WIB)
      try {
        final fnRes = await client.functions
            .invoke(
              'create-midtrans-payment',
              body: {'action': 'next_daily_queue'},
            )
            .timeout(const Duration(seconds: 6));
        if (fnRes.status < 400 && fnRes.data is Map) {
          final data = Map<String, dynamic>.from(fnRes.data as Map);
          final q = (data['queue_number'] as num?)?.toInt();
          final dc = data['date_code']?.toString() ?? localDateCode;
          if (q != null && q > 0) {
            return finalizeAllocation(q, dc);
          }
        }
      } catch (e) {
        debugPrint('Notice: next_daily_queue Edge Function fallback skipped: $e');
      }

      // 3. Direct Supabase orders table fallback for today (WIB)
      try {
        final todayPrefix = 'INV/$localDateCode/';
        final startOfDayWib = '${wibYmd}T00:00:00+07:00';
        final rows = await client
            .from('orders')
            .select('invoice_number, queue_number')
            .gte('created_at', startOfDayWib)
            .timeout(const Duration(seconds: 5));
        int maxRemoteToday = 0;
        for (final raw in (rows as List)) {
          final map = Map<String, dynamic>.from(raw as Map);
          final q = (map['queue_number'] as num?)?.toInt() ?? 0;
          if (q > maxRemoteToday && q < 5000) maxRemoteToday = q;
          final inv = map['invoice_number']?.toString() ?? '';
          final invSeq = parseSeqFromInvoice(inv, todayPrefix);
          if (invSeq > maxRemoteToday) maxRemoteToday = invSeq;
        }
        final localMax = _computeLocalMaxSeqToday(localDateCode);
        final highest = maxRemoteToday > localMax ? maxRemoteToday : localMax;
        return finalizeAllocation(highest + 1, localDateCode);
      } catch (directErr) {
        debugPrint('Notice: direct daily queue query skipped: $directErr');
      }
    }

    // 4. Offline / local daily counter fallback (counts ONLY today's orders, resets daily to 1)
    final localMax = _computeLocalMaxSeqToday(localDateCode);
    return finalizeAllocation(localMax + 1, localDateCode);
  }

  int _computeLocalMaxSeqToday(String wibDateCode) {
    int maxSeqToday = 0;
    final todayPrefix = 'INV/$wibDateCode/';
    final seenIds = <String>{};
    for (final existing in [
      ..._syncStore.getCachedOrders(),
      ..._localFallbackOrders,
    ]) {
      if (!seenIds.add(existing.id)) continue;
      final createdWib = existing.createdAt.toUtc().add(
        const Duration(hours: 7),
      );
      final createdDateCode =
          '${createdWib.year}${createdWib.month.toString().padLeft(2, '0')}${createdWib.day.toString().padLeft(2, '0')}';
      final isToday =
          createdDateCode == wibDateCode ||
          existing.invoiceNumber.startsWith(todayPrefix);
      if (!isToday) continue;

      if (existing.queueNumber != null &&
          existing.queueNumber! > maxSeqToday &&
          existing.queueNumber! < 5000) {
        maxSeqToday = existing.queueNumber!;
      }
      if (existing.invoiceNumber.startsWith(todayPrefix)) {
        final tail = int.tryParse(
          existing.invoiceNumber.substring(todayPrefix.length),
        );
        if (tail != null && tail < 5000 && tail > maxSeqToday) {
          maxSeqToday = tail;
        }
      }
    }
    return maxSeqToday;
  }

  Future<OrderModel?> createOrder({
    required String orderType, // 'dine_in', 'takeaway', 'delivery'
    String? tableId,
    String? tableNumber,
    String? customerId,
    String? customerName,
    String? customerEmail,
    String? customerPhone,
    String? deliveryAddress,
    String? cashierId,
    String? cashierName,
    required List<OrderItemModel> items,
    required String paymentMethod, // 'cash', 'qris', 'transfer'
    required double amountPaid,
    required double changeAmount,
    String? referenceNumber,
    String? generalNotes,
    String initialStatus = OrderStatuses.pending,
    String? initialPaymentStatus,
    bool awaitRemotePush = false,
  }) async {
    final orderId = const Uuid().v4();
    final now = DateTime.now();
    final allocated = await _allocateDailyQueueAndInvoice(now);
    final int allocatedQueueNumber = allocated.queueNumber;
    final String invoiceNumber = allocated.invoiceNumber;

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

    final isWalkInPosOrder =
        cashierId != null && cashierId.trim().isNotEmpty;
    final resolvedRemoteUid = isWalkInPosOrder && (customerId == null || customerId.trim().isEmpty)
        ? null
        : await _resolveRemoteCustomerUuid(
            explicitCustomerId: customerId,
            customerEmail: isWalkInPosOrder
                ? customerEmail
                : AuthService.instance.currentProfile?.email,
          );
    final effectiveCustomerId =
        resolvedRemoteUid ??
        ((customerId != null && customerId.trim().isNotEmpty)
            ? customerId.trim()
            : (isWalkInPosOrder
                  ? null
                  : AuthService.instance.currentProfile?.id));

    final effectiveCustomerEmail =
        (customerEmail != null && customerEmail.trim().isNotEmpty)
        ? customerEmail.trim().toLowerCase()
        : (isWalkInPosOrder
              ? null
              : AuthService.instance.currentProfile?.email
                    ?.trim()
                    .toLowerCase());

    final cleanRef =
        (referenceNumber != null && referenceNumber.trim().isNotEmpty)
        ? referenceNumber.trim()
        : null;

    final resolvedPaymentStatus =
        initialPaymentStatus ??
        (initialStatus == OrderStatuses.waitingValidation ? 'pending' : 'paid');

    final order = OrderModel(
      id: orderId,
      invoiceNumber: invoiceNumber,
      orderType: orderType,
      tableId: tableId,
      tableNumber: tableNumber,
      queueNumber: allocatedQueueNumber,
      customerId: effectiveCustomerId,
      customerName: customerName,
      customerEmail: effectiveCustomerEmail,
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
      paymentStatus: resolvedPaymentStatus,
      paymentReference: cleanRef,
      paidAt: resolvedPaymentStatus == 'paid' ? now : null,
      isSynced: 0,
    );

    final payment = PaymentModel(
      id: const Uuid().v4(),
      orderId: orderId,
      paymentMethod: paymentMethod,
      amountPaid: amountPaid,
      changeAmount: changeAmount,
      referenceNumber: cleanRef,
      paymentStatus: resolvedPaymentStatus,
      paidAt: now,
      isSynced: 0,
    );

    // 1. Always persist order, owner link & payment locally first with is_synced = 0
    await _syncStore.upsertOrder(order, isSynced: 0);
    await _syncStore.linkOrderOwner(
      orderId,
      customerId: effectiveCustomerId,
      email: effectiveCustomerEmail,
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
      _localFallbackOrders.insert(0, order);
      Future<void> pushTask() async {
        try {
          await _pushOrderToSupabase(order, payment);
          await _syncStore.markOrderAndChildrenSynced(order.id);
          _localFallbackOrders.removeWhere((o) => o.id == order.id);

          if (orderType == 'dine_in' &&
              tableId != null &&
              initialStatus != OrderStatuses.waitingValidation) {
            try {
              await updateTableStatus(tableId, 'occupied', orderId: orderId);
            } catch (_) {}
          }
        } catch (e) {
          debugPrint(
            'Error createOrder Supabase (saved offline is_synced=0): $e',
          );
        }
        try {
          await Future.wait([
            fetchOrders(),
            fetchProducts(),
            fetchStockMovements(),
          ]);
        } catch (_) {}
      }

      if (awaitRemotePush) {
        try {
          await _pushOrderToSupabase(
            order,
            payment,
          ).timeout(const Duration(seconds: 15));
          await _syncStore.markOrderAndChildrenSynced(order.id);
          _localFallbackOrders.removeWhere((o) => o.id == order.id);
          unawaited(() async {
            try {
              await Future.wait([
                fetchOrders(),
                fetchProducts(),
                fetchStockMovements(),
              ]);
            } catch (_) {}
          }());
        } catch (e) {
          debugPrint(
            'Error createOrder awaitRemotePush (saved offline is_synced=0): $e',
          );
        }
      } else {
        // The order is already persisted locally (is_synced=0). Push to Supabase
        // in the background so checkout doesn't block on network/schema retries.
        unawaited(pushTask());
      }
      if (initialStatus == OrderStatuses.pending) {
        _newOrderAlertController.add(order);
      }
      return order;
    }

    // Offline / local mode execution
    _demoOrders.insert(0, order);

    if (orderType == 'dine_in' &&
        tableId != null &&
        initialStatus != OrderStatuses.waitingValidation) {
      await updateTableStatus(tableId, 'occupied', orderId: orderId);
    }

    _ordersStreamController.add(_collectMergedLocalOrders());
    if (initialStatus == OrderStatuses.pending ||
        initialStatus == OrderStatuses.processing) {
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

  String _formatOrderError(Object error) => _formatSupabaseError(error);

  Future<List<dynamic>> _executeRemoteOrderStatusUpdate({
    required String matchColumn,
    required String matchValue,
    required String newStatus,
    required DateTime now,
  }) async {
    Future<List<dynamic>> runUpdate(Map<String, dynamic> payload) async {
      try {
        return await client
            .from('orders')
            .update(payload)
            .eq(matchColumn, matchValue)
            .select('*, order_items(*)')
            .timeout(_syncTimeout);
      } catch (selectErr) {
        final msg = selectErr.toString().toLowerCase();
        final isPayloadColErr =
            _isMissingColumnError(selectErr) && msg.contains('updated_at');
        if (!isPayloadColErr &&
            (msg.contains('order_items') ||
                msg.contains('relationship') ||
                msg.contains('pgrst200') ||
                msg.contains('42501') ||
                msg.contains('permission'))) {
          return await client
              .from('orders')
              .update(payload)
              .eq(matchColumn, matchValue)
              .select('id, status')
              .timeout(_syncTimeout);
        }
        rethrow;
      }
    }

    try {
      return await runUpdate({
        'status': newStatus,
        'updated_at': now.toUtc().toIso8601String(),
      });
    } catch (colErr) {
      if (_isMissingColumnError(colErr) &&
          colErr.toString().toLowerCase().contains('updated_at')) {
        return await runUpdate({'status': newStatus});
      }
      rethrow;
    }
  }

  Future<bool> updateOrderStatus(String orderId, String newStatus) async {
    _lastOrderError = null;
    _bumpOrdersMutationEpoch();
    final canonicalStatus = OrderStatuses.normalize(newStatus);
    final now = DateTime.now();

    final fallbackIdx = _localFallbackOrders.indexWhere((o) => o.id == orderId);
    final demoIdx = _demoOrders.indexWhere((o) => o.id == orderId);
    final cachedOrder = _syncStore.getOrderById(orderId);

    final OrderModel? previousOrder = fallbackIdx != -1
        ? _localFallbackOrders[fallbackIdx]
        : (demoIdx != -1 ? _demoOrders[demoIdx] : cachedOrder);
    final bool wasUnsyncedBeforeUpdate = previousOrder?.isSynced == 0;

    final orderNumber = previousOrder?.invoiceNumber.trim() ?? '';
    final authUid = isConnected ? _client?.auth.currentUser?.id : null;
    debugPrint(
      'updateOrderStatus: order.id=$orderId, orderNumber=$orderNumber, authUserId=$authUid, newStatus=$canonicalStatus',
    );

    if (previousOrder != null) {
      final updatedOrder = previousOrder.copyWith(
        status: canonicalStatus,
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
          (canonicalStatus == OrderStatuses.pending ||
              canonicalStatus == OrderStatuses.processing)) {
        _newOrderAlertController.add(updatedOrder);
      }
    }

    // Also update payment status locally if Cashier validated pending cash order
    final existingPay = _syncStore.getPaymentForOrder(orderId);
    PaymentModel? previousPay;
    if (existingPay != null &&
        existingPay.paymentStatus != 'paid' &&
        (canonicalStatus == OrderStatuses.pending ||
            canonicalStatus == OrderStatuses.processing)) {
      previousPay = existingPay;
      await _syncStore.upsertPayment(
        existingPay.copyWith(paymentStatus: 'paid', isSynced: 0),
        isSynced: 0,
      );
    }

    if (isConnected) {
      bool remoteSucceeded = false;
      try {
        List<dynamic> updatedRows = [];
        String effectiveOrderId = orderId;

        if (_isValidUuid(orderId)) {
          updatedRows = await _executeRemoteOrderStatusUpdate(
            matchColumn: 'id',
            matchValue: orderId,
            newStatus: canonicalStatus,
            now: now,
          );
        }

        if (updatedRows.isEmpty && orderNumber.isNotEmpty) {
          debugPrint(
            'updateOrderStatus 0 rows by id -> order.id=$orderId, order.orderNumber=$orderNumber, authUserId=$authUid; retrying by invoice_number/order_number',
          );
          try {
            updatedRows = await _executeRemoteOrderStatusUpdate(
              matchColumn: 'invoice_number',
              matchValue: orderNumber,
              newStatus: canonicalStatus,
              now: now,
            );
          } catch (invErr) {
            if (_isMissingColumnError(invErr) &&
                invErr.toString().toLowerCase().contains('invoice_number')) {
              updatedRows = await _executeRemoteOrderStatusUpdate(
                matchColumn: 'order_number',
                matchValue: orderNumber,
                newStatus: canonicalStatus,
                now: now,
              );
            } else {
              rethrow;
            }
          }
        }

        if (updatedRows.isEmpty &&
            wasUnsyncedBeforeUpdate &&
            previousOrder != null) {
          final orderToPush = previousOrder.copyWith(
            status: canonicalStatus,
            updatedAt: now,
            isSynced: 0,
          );
          final payToPush = _syncStore.getPaymentForOrder(orderId);
          await _pushOrderToSupabase(
            orderToPush,
            payToPush,
          ).timeout(_syncTimeout);
          updatedRows = [
            {'id': orderId, 'status': canonicalStatus},
          ];
        }

        if (updatedRows.isEmpty) {
          debugPrint(
            'updateOrderStatus FAILED (0 rows updated): order.id=$orderId, order.orderNumber=$orderNumber, authUserId=$authUid',
          );
          throw StateError(
            'Update status ditolak oleh RLS Supabase atau pesanan tidak ditemukan (0 baris diperbarui, order.id=$orderId, orderNumber=$orderNumber, authUserId=$authUid).',
          );
        }

        final returnedMap = Map<String, dynamic>.from(updatedRows.first as Map);
        final returnedId = returnedMap['id']?.toString();
        if (returnedId != null && returnedId.isNotEmpty) {
          effectiveOrderId = returnedId;
        }
        final hasFullOrderFields =
            returnedMap['invoice_number'] != null ||
            returnedMap['order_number'] != null;
        final List<OrderItemModel>? resolvedReturnedItems = () {
          final prevItems = previousOrder?.items ?? const <OrderItemModel>[];
          final parsedRaw = OrderModel.fromMap(returnedMap).items;
          if (parsedRaw.isEmpty) {
            return prevItems.isNotEmpty
                ? LocalSyncStore.sortOrderItems(prevItems)
                : null;
          }
          final prevById = {for (final i in prevItems) i.id: i};
          final prodNameById = {
            for (final p in _syncStore.getCachedProducts()) p.id: p.name,
            for (final p in _demoProducts) p.id: p.name,
          };
          return LocalSyncStore.sortOrderItems(
            parsedRaw.map((item) {
              final hasGenericName =
                  item.productName.trim().isEmpty ||
                  item.productName.trim().toLowerCase() == 'item';
              if (!hasGenericName) return item;
              final prevMatch = prevById[item.id];
              final resolvedName =
                  (prevMatch != null &&
                      prevMatch.productName.trim().isNotEmpty &&
                      prevMatch.productName.trim().toLowerCase() != 'item')
                  ? prevMatch.productName
                  : (item.productId != null
                        ? (prodNameById[item.productId!] ?? item.productName)
                        : item.productName);
              return item.copyWith(productName: resolvedName);
            }).toList(),
          );
        }();
        final returnedOrder = hasFullOrderFields
            ? OrderModel.fromMap(
                returnedMap,
                items: resolvedReturnedItems,
                paymentMethod: previousOrder?.paymentMethod,
                paymentStatus: previousOrder?.paymentStatus,
                midtransOrderId: previousOrder?.midtransOrderId,
                paymentReference: previousOrder?.paymentReference,
                paidAt: previousOrder?.paidAt,
              )
            : (previousOrder?.copyWith(
                    status: OrderStatuses.normalize(
                      returnedMap['status']?.toString() ?? canonicalStatus,
                    ),
                    updatedAt: now,
                    isSynced: 1,
                  ) ??
                  OrderModel.fromMap(returnedMap));
        await _syncStore.upsertOrder(
          returnedOrder.copyWith(isSynced: 1),
          isSynced: 1,
          preserveItemSyncFlags: true,
        );

        if (canonicalStatus == OrderStatuses.pending ||
            canonicalStatus == OrderStatuses.processing) {
          try {
            await client
                .from('payments')
                .update({
                  'payment_status': 'paid',
                  'paid_at': now.toUtc().toIso8601String(),
                })
                .eq('order_id', effectiveOrderId)
                .eq('payment_status', 'pending')
                .timeout(_syncTimeout);
          } catch (payErr) {
            _logSupabaseError(
              'update payment_status ($effectiveOrderId)',
              payErr,
            );
          }
        } else if (canonicalStatus == OrderStatuses.cancelled) {
          try {
            await client
                .from('payments')
                .update({'payment_status': 'failed'})
                .eq('order_id', effectiveOrderId)
                .eq('payment_status', 'pending')
                .timeout(_syncTimeout);
          } catch (payErr) {
            _logSupabaseError(
              'update payment_status failed ($effectiveOrderId)',
              payErr,
            );
          }
        }
        await _syncStore.markOrderAndChildrenSynced(orderId);
        if (effectiveOrderId != orderId) {
          await _syncStore.markOrderAndChildrenSynced(effectiveOrderId);
        }

        if (canonicalStatus == OrderStatuses.completed ||
            canonicalStatus == OrderStatuses.cancelled) {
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
        remoteSucceeded = true;
      } catch (e) {
        _logSupabaseError(
          'updateOrderStatus (order.id=$orderId, orderNumber=$orderNumber, authUserId=$authUid -> $canonicalStatus)',
          e,
        );
        if ((_isOfflineNetworkError(e) || wasUnsyncedBeforeUpdate) &&
            previousOrder != null) {
          // Offline, or the order itself hasn't reached the cloud yet: keep the
          // new status locally (is_synced = 0) so Dapur sees it, and let
          // syncPendingData push it later instead of rolling back.
          _ordersStreamController.add(_collectMergedLocalOrders());
          return true;
        }

        // Database / RLS / constraint error: rollback local state and surface exact error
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

      if (remoteSucceeded) {
        try {
          await fetchOrders();
        } catch (refreshErr) {
          _logSupabaseError(
            'updateOrderStatus post-update fetchOrders',
            refreshErr,
          );
          _ordersStreamController.add(_collectMergedLocalOrders());
        }
        return true;
      }
    }

    if (previousOrder == null) {
      _lastOrderError = 'Pesanan tidak ditemukan untuk diperbarui.';
      return false;
    }

    if (previousOrder.tableId != null) {
      if (canonicalStatus == OrderStatuses.pending ||
          canonicalStatus == OrderStatuses.processing) {
        await updateTableStatus(
          previousOrder.tableId!,
          'occupied',
          orderId: orderId,
        );
      } else if (canonicalStatus == OrderStatuses.completed ||
          canonicalStatus == OrderStatuses.cancelled) {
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
    _bumpOrdersMutationEpoch();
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
        _localFallbackOrders[fallbackIdx] = order.copyWith(
          items: LocalSyncStore.sortOrderItems(updatedItems),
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
        _demoOrders[oIdx] = order.copyWith(
          items: LocalSyncStore.sortOrderItems(updatedItems),
        );
        updatedLocally = true;
      }
    }

    final storeUpdated = await _syncStore.updateOrderItemCompleted(
      orderId,
      itemId,
      completed,
      isSynced: 0,
    );
    if (storeUpdated) {
      updatedLocally = true;
    }
    if (updatedLocally && !isConnected) {
      _ordersStreamController.add(_collectMergedLocalOrders());
    }

    if (isConnected) {
      try {
        await client
            .from('order_items')
            .update({'is_completed': completed})
            .eq('id', itemId)
            .timeout(_syncTimeout);
        await _syncStore.markOrderItemSynced(orderId, itemId);
        return true;
      } catch (e) {
        debugPrint('Error toggleOrderItemCompleted (queued offline): $e');
        if (updatedLocally) {
          return true;
        }
      }
    }

    return updatedLocally;
  }

  /// Marks all items in [orderId] as completed (used when kitchen finishes an order directly).
  Future<bool> markAllOrderItemsCompleted(String orderId) async {
    _bumpOrdersMutationEpoch();
    bool updatedLocally = false;
    final fallbackIdx = _localFallbackOrders.indexWhere((o) => o.id == orderId);
    if (fallbackIdx != -1) {
      final order = _localFallbackOrders[fallbackIdx];
      final updated = order.copyWith(
        items: LocalSyncStore.sortOrderItems(
          order.items
              .map((i) => i.copyWith(isCompleted: true, isSynced: 0))
              .toList(),
        ),
      );
      _localFallbackOrders[fallbackIdx] = updated;
      updatedLocally = true;
    }

    final oIdx = _demoOrders.indexWhere((o) => o.id == orderId);
    if (oIdx != -1) {
      final order = _demoOrders[oIdx];
      final updated = order.copyWith(
        items: LocalSyncStore.sortOrderItems(
          order.items
              .map((i) => i.copyWith(isCompleted: true, isSynced: 0))
              .toList(),
        ),
      );
      _demoOrders[oIdx] = updated;
      updatedLocally = true;
    }

    final storeUpdated = await _syncStore.markAllOrderItemsCompletedLocal(
      orderId,
      isSynced: 0,
    );
    if (storeUpdated) {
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
              .eq('order_id', orderId)
              .timeout(_syncTimeout);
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
        unit: 'cup',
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
        unit: 'pcs',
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
        unit: 'cup',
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
        unit: 'cup',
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
        unit: 'cup',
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
        unit: 'cup',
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
        unit: 'cup',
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
        unit: 'porsi',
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
        unit: 'porsi',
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
        unit: 'porsi',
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
        unit: 'pcs',
        imageUrl: 'assets/images/products/butter_croissant.png',
      ),
    ]);

    // No hardcoded dummy orders (_demoOrders) so queue/antrean screens always
    // reflect real Supabase / local checkout transactions without mock leaks.
    final now = DateTime.now();

    _demoStockMovements.addAll([
      StockMovementModel(
        id: 'sm_demo_01',
        productId: 'p1',
        productName: 'COFFI Aren',
        type: 'out',
        quantity: -2,
        stockBefore: 37,
        stockAfter: 35,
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
  }

  @visibleForTesting
  void resetOrdersForTest() {
    _demoOrders.clear();
    _localFallbackOrders.clear();
    _lastOrderError = null;
    _ordersStreamController.add(const []);
  }
}
