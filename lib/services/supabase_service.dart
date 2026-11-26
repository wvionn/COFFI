import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../core/constants/supabase_config.dart';
import '../models/category_model.dart';
import '../models/order_item_model.dart';
import '../models/order_model.dart';
import '../models/payment_model.dart';
import '../models/product_model.dart';
import '../models/stock_movement_model.dart';
import '../models/table_model.dart';

class SupabaseService {
  static final SupabaseService instance = SupabaseService._internal();
  SupabaseService._internal();

  SupabaseClient? _client;
  bool _isInitialized = false;

  // Stream controllers for Realtime updates
  final _ordersStreamController =
      StreamController<List<OrderModel>>.broadcast();
  final _tablesStreamController =
      StreamController<List<TableModel>>.broadcast();
  final _productsStreamController =
      StreamController<List<ProductModel>>.broadcast();
  final _newOrderAlertController = StreamController<OrderModel>.broadcast();

  Stream<List<OrderModel>> get ordersStream => _ordersStreamController.stream;
  Stream<List<TableModel>> get tablesStream => _tablesStreamController.stream;
  Stream<List<ProductModel>> get productsStream =>
      _productsStreamController.stream;
  Stream<OrderModel> get newOrderAlertStream => _newOrderAlertController.stream;

  // In-memory demo data store (Active fallback and cache)
  final List<CategoryModel> _demoCategories = [];
  final List<TableModel> _demoTables = [];
  final List<ProductModel> _demoProducts = [];
  final List<OrderModel> _demoOrders = [];
  final List<OrderModel> _localFallbackOrders = [];
  final List<StockMovementModel> _demoStockMovements = [];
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

  /// Initialize Supabase
  Future<void> initialize() async {
    _initDemoData();

    // In widget tests, avoid platform channels & network requests
    final isFlutterTest =
        !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');
    if (isFlutterTest) {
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
              fetchOrders();
              if (payload.eventType == PostgresChangeEvent.insert) {
                final newRecord = payload.newRecord;
                final newOrder = OrderModel.fromMap(newRecord);
                _newOrderAlertController.add(newOrder);
              }
            },
          )
          .subscribe();

      _client!
          .channel('public:cafe_tables')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'cafe_tables',
            callback: (payload) {
              fetchTables();
            },
          )
          .subscribe();

      _client!
          .channel('public:products')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'products',
            callback: (payload) {
              fetchProducts();
            },
          )
          .subscribe();
    } catch (e) {
      debugPrint('Realtime channel subscription error: $e');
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

  Future<List<ProductModel>> fetchProducts() async {
    await _ensureBarcodeCacheLoaded();
    if (isConnected) {
      try {
        final data = await client
            .from('products')
            .select()
            .order('name', ascending: true);
        final list = _mergeCachedBarcodes(
          (data as List).map((e) => ProductModel.fromMap(e)).toList(),
        );
        _productsStreamController.add(list);
        return list;
      } catch (e) {
        debugPrint('Error fetchProducts: $e');
      }
    }
    final demoList = _mergeCachedBarcodes(List.from(_demoProducts));
    _productsStreamController.add(demoList);
    return demoList;
  }

  Future<bool> saveProduct(ProductModel product) async {
    await _persistProductBarcode(product.id, product.barcode);
    if (isConnected && _isValidUuid(product.id)) {
      try {
        final payload = Map<String, dynamic>.from(product.toMap());
        if (!_isValidUuid(payload['category_id'])) {
          payload['category_id'] = null;
        }
        try {
          await client.from('products').upsert(payload);
        } catch (_) {
          // Fallback for live Supabase schema without 'barcode' or with selling_price/purchase_price/current_stock
          final altPayload = {
            'id': product.id,
            'category_id': _isValidUuid(product.categoryId)
                ? product.categoryId
                : null,
            'name': product.name,
            'description': product.description,
            'selling_price': product.price,
            'purchase_price': product.costPrice,
            'current_stock': product.stock,
            'min_stock': product.minStock,
            'unit': product.displayUnit,
            'is_active': product.isActive,
            'image_url': product.imageUrl,
          };
          await client.from('products').upsert(altPayload);
        }
        await fetchProducts();
        return true;
      } catch (e) {
        debugPrint('Error saveProduct: $e');
      }
    }

    final index = _demoProducts.indexWhere((p) => p.id == product.id);
    if (index != -1) {
      _demoProducts[index] = product;
    } else {
      _demoProducts.add(product);
    }
    _productsStreamController.add(List.from(_demoProducts));
    return true;
  }

  Future<bool> deleteProduct(String productId) async {
    if (isConnected && _isValidUuid(productId)) {
      try {
        await client.from('products').delete().eq('id', productId);
        await fetchProducts();
        return true;
      } catch (e) {
        debugPrint('Error deleteProduct: $e');
      }
    }

    _demoProducts.removeWhere((p) => p.id == productId);
    _productsStreamController.add(List.from(_demoProducts));
    return true;
  }

  Future<bool> toggleProductSoldOut(String productId, bool isSoldOut) async {
    // Mode 86: if soldOut -> isActive = false
    if (isConnected && _isValidUuid(productId)) {
      try {
        await client
            .from('products')
            .update({'is_active': !isSoldOut})
            .eq('id', productId);
        await fetchProducts();
        return true;
      } catch (e) {
        debugPrint('Error toggleProductSoldOut: $e');
      }
    }

    final index = _demoProducts.indexWhere((p) => p.id == productId);
    if (index != -1) {
      _demoProducts[index] = _demoProducts[index].copyWith(
        isActive: !isSoldOut,
      );
      _productsStreamController.add(List.from(_demoProducts));
      return true;
    }
    return false;
  }

  // =========================================================================
  // STOCK MANAGEMENT & OPNAME
  // =========================================================================

  Future<List<StockMovementModel>> fetchStockMovements() async {
    if (isConnected) {
      try {
        final data = await client
            .from('stock_movements')
            .select()
            .order('created_at', ascending: false)
            .limit(100);
        return (data as List)
            .map((e) => StockMovementModel.fromMap(e))
            .toList();
      } catch (e) {
        debugPrint('Error fetchStockMovements: $e');
      }
    }
    return List.from(_demoStockMovements);
  }

  Future<bool> restockProduct({
    required String productId,
    required int addQuantity,
    required double buyCost,
    String? notes,
    int? currentStock,
    String? productName,
  }) async {
    int before = currentStock ?? 0;
    String resolvedName = productName ?? 'Produk';

    final demoIndex = _demoProducts.indexWhere((p) => p.id == productId);
    if (demoIndex != -1) {
      before = currentStock ?? _demoProducts[demoIndex].stock;
      resolvedName = productName ?? _demoProducts[demoIndex].name;
    }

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
        }

        final after = before + addQuantity;
        final movement = StockMovementModel(
          id: const Uuid().v4(),
          productId: productId,
          productName: resolvedName,
          type: 'in',
          quantity: addQuantity,
          stockBefore: before,
          stockAfter: after,
          notes: notes ?? 'Restock masuk',
          createdAt: DateTime.now(),
        );

        await client
            .from('products')
            .update({
              usesCurrentStockCol ? 'current_stock' : 'stock': after,
              'is_active': true,
            })
            .eq('id', productId);

        try {
          await client.from('stock_movements').insert(movement.toMap());
        } catch (moveErr) {
          debugPrint('Notice: stock_movements insert failed: $moveErr');
          _demoStockMovements.insert(0, movement);
        }

        await fetchProducts();
        return true;
      } catch (e) {
        debugPrint('Error restockProduct (Supabase): $e');
      }
    }

    final after = before + addQuantity;
    final movement = StockMovementModel(
      id: const Uuid().v4(),
      productId: productId,
      productName: resolvedName,
      type: 'in',
      quantity: addQuantity,
      stockBefore: before,
      stockAfter: after,
      notes: notes ?? 'Restock masuk',
      createdAt: DateTime.now(),
    );

    if (demoIndex != -1) {
      _demoProducts[demoIndex] = _demoProducts[demoIndex].copyWith(
        stock: after,
        isActive: true,
      );
      _demoStockMovements.insert(0, movement);
      _productsStreamController.add(List.from(_demoProducts));
      return true;
    }
    return false;
  }

  Future<bool> stockOpname({
    required String productId,
    required int actualPhysicalStock,
    required String reason,
    int? currentStock,
    String? productName,
  }) async {
    int before = currentStock ?? 0;
    String resolvedName = productName ?? 'Produk';

    final demoIndex = _demoProducts.indexWhere((p) => p.id == productId);
    if (demoIndex != -1) {
      before = currentStock ?? _demoProducts[demoIndex].stock;
      resolvedName = productName ?? _demoProducts[demoIndex].name;
    }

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
        }

        final diff = actualPhysicalStock - before;
        final movement = StockMovementModel(
          id: const Uuid().v4(),
          productId: productId,
          productName: resolvedName,
          type: 'adjustment',
          quantity: diff,
          stockBefore: before,
          stockAfter: actualPhysicalStock,
          notes: 'Opname: $reason',
          createdAt: DateTime.now(),
        );

        await client
            .from('products')
            .update({
              usesCurrentStockCol ? 'current_stock' : 'stock':
                  actualPhysicalStock,
              'is_active': actualPhysicalStock > 0,
            })
            .eq('id', productId);

        try {
          await client.from('stock_movements').insert(movement.toMap());
        } catch (moveErr) {
          debugPrint('Notice: stock_movements insert failed: $moveErr');
          _demoStockMovements.insert(0, movement);
        }

        await fetchProducts();
        return true;
      } catch (e) {
        debugPrint('Error stockOpname (Supabase): $e');
      }
    }

    final diff = actualPhysicalStock - before;
    final movement = StockMovementModel(
      id: const Uuid().v4(),
      productId: productId,
      productName: resolvedName,
      type: 'adjustment',
      quantity: diff,
      stockBefore: before,
      stockAfter: actualPhysicalStock,
      notes: 'Opname: $reason',
      createdAt: DateTime.now(),
    );

    if (demoIndex != -1) {
      _demoProducts[demoIndex] = _demoProducts[demoIndex].copyWith(
        stock: actualPhysicalStock,
        isActive: actualPhysicalStock > 0,
      );
      _demoStockMovements.insert(0, movement);
      _productsStreamController.add(List.from(_demoProducts));
      return true;
    }
    return false;
  }

  // =========================================================================
  // ORDERS & POS TRANSACTIONS
  // =========================================================================

  Future<List<OrderModel>> fetchOrders() async {
    if (isConnected) {
      try {
        final ordersData = await client
            .from('orders')
            .select()
            .order('created_at', ascending: false)
            .limit(100);

        final orderRows = ordersData as List;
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

        final List<OrderModel> fullOrders = [];
        final Set<String> dbOrderIds = {};
        for (final o in orderRows) {
          final oid = o['id']?.toString() ?? '';
          dbOrderIds.add(oid);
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
          fullOrders.add(
            OrderModel.fromMap(
              o,
              items: items,
              paymentMethod: paymentByOrderId[oid],
            ),
          );
        }

        // Merge any unpersisted session fallback orders without reviving DB-persisted or stale demo orders
        for (final localOrder in _localFallbackOrders) {
          if (!dbOrderIds.contains(localOrder.id)) {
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

    _ordersStreamController.add(List.from(_demoOrders));
    return List.from(_demoOrders);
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
    String initialStatus = 'pending',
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
      mappedItems.add(item.copyWith(id: const Uuid().v4(), orderId: orderId));
    }

    final taxAmount = (subtotal * 0.10); // PB1 10%
    final totalAmount = subtotal + taxAmount;

    String? finalNotes = generalNotes;
    if (orderType == 'delivery' &&
        deliveryAddress != null &&
        deliveryAddress.isNotEmpty) {
      finalNotes =
          "📍 [DELIVERY] Alamat: $deliveryAddress | HP: ${customerPhone ?? '-'}${generalNotes != null && generalNotes.isNotEmpty ? ' | Catatan: $generalNotes' : ''}";
    }

    final order = OrderModel(
      id: orderId,
      invoiceNumber: invoiceNumber,
      orderType: orderType,
      tableId: tableId,
      tableNumber: tableNumber,
      customerId: customerId,
      customerName: customerName,
      customerPhone: customerPhone,
      deliveryAddress: deliveryAddress,
      cashierId: cashierId,
      cashierName: cashierName,
      status: initialStatus,
      subtotalAmount: subtotal,
      taxAmount: taxAmount,
      totalAmount: totalAmount,
      totalHpp: totalHpp,
      notes: finalNotes,
      createdAt: now,
      items: mappedItems,
      paymentMethod: paymentMethod,
    );

    final payment = PaymentModel(
      id: const Uuid().v4(),
      orderId: orderId,
      paymentMethod: paymentMethod,
      amountPaid: amountPaid,
      changeAmount: changeAmount,
      paymentStatus:
          initialStatus == 'menunggu_validasi' && paymentMethod == 'cash'
          ? 'pending'
          : 'paid',
      paidAt: now,
    );

    if (isConnected) {
      try {
        final orderData = Map<String, dynamic>.from(order.toMap());
        if (!_isValidUuid(orderData['table_id'])) orderData['table_id'] = null;
        if (!_isValidUuid(orderData['customer_id']))
          orderData['customer_id'] = null;
        if (!_isValidUuid(orderData['cashier_id']))
          orderData['cashier_id'] = null;

        final mappedItemsData = mappedItems.map((e) {
          final itemMap = Map<String, dynamic>.from(e.toMap());
          if (!_isValidUuid(itemMap['product_id']))
            itemMap['product_id'] = null;
          return itemMap;
        }).toList();

        try {
          await client.from('orders').insert(orderData);
          await client.from('order_items').insert(mappedItemsData);
          await client.from('payments').insert(payment.toMap());
        } catch (schemaErr) {
          debugPrint(
            'Notice: retrying createOrder with live Supabase schema: $schemaErr',
          );
          final liveOrderData = {
            'id': orderId,
            'order_number': invoiceNumber,
            'order_type': orderType,
            'customer_name': customerName ?? 'Pelanggan',
            'status': initialStatus,
            'subtotal': subtotal,
            'tax': taxAmount,
            'total_amount': totalAmount,
            'notes': finalNotes,
            'created_at': now.toIso8601String(),
          };
          final liveItemsData = mappedItems
              .where((e) => _isValidUuid(e.productId))
              .map(
                (e) => {
                  'id': e.id,
                  'order_id': orderId,
                  'product_id': e.productId,
                  'quantity': e.quantity,
                  'unit_price': e.unitPrice,
                  'subtotal': e.subtotal,
                },
              )
              .toList();
          final livePaymentData = {
            'id': payment.id,
            'order_id': orderId,
            'payment_method': paymentMethod == 'cashless'
                ? 'qris'
                : paymentMethod,
            'amount_paid': amountPaid,
            'change_amount': changeAmount,
            'payment_status': payment.paymentStatus,
            'created_at': now.toIso8601String(),
          };

          await client.from('orders').insert(liveOrderData);
          if (liveItemsData.isNotEmpty) {
            await client.from('order_items').insert(liveItemsData);
          }
          try {
            await client.from('payments').insert(livePaymentData);
          } catch (payErr) {
            debugPrint('Notice: live payments insert skipped: $payErr');
          }
        }

        if (orderType == 'dine_in' &&
            tableId != null &&
            initialStatus != 'menunggu_validasi') {
          try {
            await updateTableStatus(tableId, 'occupied', orderId: orderId);
          } catch (_) {}
        }

        await fetchOrders();
        if (initialStatus == 'pending') {
          _newOrderAlertController.add(order);
        }
        return order;
      } catch (e) {
        debugPrint('Error createOrder Supabase: $e');
        // Connected mode fallback: store ONLY in _localFallbackOrders so static demo data never leaks
        _localFallbackOrders.insert(0, order);
        await fetchOrders();
        if (initialStatus == 'pending') {
          _newOrderAlertController.add(order);
        }
        return order;
      }
    }

    // Offline / Demo mode execution
    _demoOrders.insert(0, order);

    // Deduct demo product stock
    for (final item in items) {
      if (item.productId != null) {
        final pIdx = _demoProducts.indexWhere((p) => p.id == item.productId);
        if (pIdx != -1) {
          final p = _demoProducts[pIdx];
          if (p.trackStock) {
            final newStock = (p.stock - item.quantity).clamp(0, 9999);
            _demoProducts[pIdx] = p.copyWith(stock: newStock);
            _demoStockMovements.insert(
              0,
              StockMovementModel(
                id: const Uuid().v4(),
                productId: p.id,
                productName: p.name,
                type: 'out',
                quantity: item.quantity,
                stockBefore: p.stock,
                stockAfter: newStock,
                referenceId: orderId,
                notes: 'Pesanan $invoiceNumber',
                createdAt: now,
              ),
            );
          }
        }
      }
    }

    // Update table status if Dine-In (and validated)
    if (orderType == 'dine_in' &&
        tableId != null &&
        initialStatus != 'menunggu_validasi') {
      await updateTableStatus(tableId, 'occupied', orderId: orderId);
    }

    _ordersStreamController.add(List.from(_demoOrders));
    _productsStreamController.add(List.from(_demoProducts));
    if (initialStatus == 'pending') {
      _newOrderAlertController.add(order);
    }

    return order;
  }

  Future<bool> updateOrderStatus(String orderId, String newStatus) async {
    final now = DateTime.now();

    // Always synchronize any local fallback / demo copy so stale statuses can NEVER reappear
    final fallbackIdx = _localFallbackOrders.indexWhere((o) => o.id == orderId);
    if (fallbackIdx != -1) {
      final current = _localFallbackOrders[fallbackIdx];
      _localFallbackOrders[fallbackIdx] = current.copyWith(
        status: newStatus,
        updatedAt: now,
      );
      if (current.status == 'menunggu_validasi' &&
          (newStatus == 'pending' || newStatus == 'diproses')) {
        _newOrderAlertController.add(_localFallbackOrders[fallbackIdx]);
      }
    }

    final demoIdx = _demoOrders.indexWhere((o) => o.id == orderId);
    if (demoIdx != -1) {
      final current = _demoOrders[demoIdx];
      _demoOrders[demoIdx] = current.copyWith(
        status: newStatus,
        updatedAt: now,
      );
      if (current.status == 'menunggu_validasi' &&
          (newStatus == 'pending' || newStatus == 'diproses')) {
        _newOrderAlertController.add(_demoOrders[demoIdx]);
      }
    }

    if (isConnected) {
      try {
        if (_isValidUuid(orderId)) {
          try {
            await client
                .from('orders')
                .update({
                  'status': newStatus,
                  'updated_at': now.toIso8601String(),
                })
                .eq('id', orderId);
          } catch (_) {
            await client
                .from('orders')
                .update({'status': newStatus})
                .eq('id', orderId);
          }
        }

        // Free table safely if matching order has a valid tableId
        if (newStatus == 'selesai' || newStatus == 'dibatalkan') {
          final String? matchedTableId = fallbackIdx != -1
              ? _localFallbackOrders[fallbackIdx].tableId
              : (demoIdx != -1 ? _demoOrders[demoIdx].tableId : null);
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
        debugPrint('Error updateOrderStatus: $e');
        if (fallbackIdx != -1) {
          await fetchOrders();
          return true;
        }
      }
    }

    if (demoIdx != -1) {
      final current = _demoOrders[demoIdx];
      if (current.tableId != null) {
        if (newStatus == 'pending' || newStatus == 'diproses') {
          await updateTableStatus(
            current.tableId!,
            'occupied',
            orderId: orderId,
          );
        } else if (newStatus == 'selesai' || newStatus == 'dibatalkan') {
          await updateTableStatus(current.tableId!, 'available', orderId: null);
        }
      }

      _ordersStreamController.add(List.from(_demoOrders));
      return true;
    }
    return fallbackIdx != -1;
  }

  Future<bool> toggleOrderItemCompleted(
    String orderId,
    String itemId,
    bool completed,
  ) async {
    final fallbackIdx = _localFallbackOrders.indexWhere((o) => o.id == orderId);
    if (fallbackIdx != -1) {
      final order = _localFallbackOrders[fallbackIdx];
      final itemIdx = order.items.indexWhere((i) => i.id == itemId);
      if (itemIdx != -1) {
        final updatedItems = List<OrderItemModel>.from(order.items);
        updatedItems[itemIdx] = updatedItems[itemIdx].copyWith(
          isCompleted: completed,
        );
        _localFallbackOrders[fallbackIdx] = order.copyWith(items: updatedItems);
      }
    }

    if (isConnected) {
      try {
        await client
            .from('order_items')
            .update({'is_completed': completed})
            .eq('id', itemId);
        await fetchOrders();
        return true;
      } catch (e) {
        debugPrint('Error toggleOrderItemCompleted: $e');
        if (fallbackIdx != -1) {
          await fetchOrders();
          return true;
        }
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
        );
        _demoOrders[oIdx] = order.copyWith(items: updatedItems);
        _ordersStreamController.add(List.from(_demoOrders));
        return true;
      }
    }
    return false;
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
        imageUrl: 'assets/images/products/butter_croissant.png',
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
        imageUrl:
            'https://images.unsplash.com/photo-1603133872878-684f208fb84b?w=500&auto=format&fit=crop&q=60',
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
        imageUrl:
            'https://images.unsplash.com/photo-1576107232684-1279f3908594?w=500&auto=format&fit=crop&q=60',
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
        imageUrl:
            'https://images.unsplash.com/photo-1584776296944-ab6fb57b0bdd?w=500&auto=format&fit=crop&q=60',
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
        quantity: 2,
        stockBefore: 37,
        stockAfter: 35,
        referenceId: demoOrderId,
        notes: 'Penjualan',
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
        createdAt: now.subtract(const Duration(hours: 2, minutes: 10)),
      ),
      StockMovementModel(
        id: 'sm_demo_03',
        productId: 'p2',
        productName: 'Iced Americano',
        type: 'out',
        quantity: 5,
        stockBefore: 45,
        stockAfter: 40,
        notes: 'Pemakaian',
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
