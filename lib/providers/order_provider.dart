import 'dart:async';
import 'package:flutter/foundation.dart';
import '../core/constants/order_status.dart';
import '../core/utils/sound_service.dart';
import '../models/order_model.dart';
import '../models/profile_model.dart';
import '../services/auth_service.dart';
import '../services/local_sync_store.dart';
import '../services/supabase_service.dart';
import 'cart_provider.dart';

class OrderProvider extends ChangeNotifier {
  final SupabaseService _service = SupabaseService.instance;

  List<OrderModel> _orders = [];
  bool _isLoading = false;
  OrderModel? _incomingAlertOrder;
  bool _soundEnabled = true;
  String? _errorMessage;
  String? _lastSyncedProfileId;
  final Set<String> _sessionCustomerOrderIds = <String>{};

  StreamSubscription? _ordersSubscription;
  StreamSubscription? _alertSubscription;
  VoidCallback? _profileListener;

  List<OrderModel> get orders => _orders;
  bool get isLoading => _isLoading;
  OrderModel? get incomingAlertOrder => _incomingAlertOrder;
  bool get soundEnabled => _soundEnabled;
  String? get errorMessage => _errorMessage;
  String? get lastSyncedProfileId => _lastSyncedProfileId;

  // Kitchen KDS & Cashier categorizations (FIFO deterministic ordering so tickets never jump)
  List<OrderModel> get waitingValidationOrders =>
      _orders.where((o) => o.isWaitingValidation).toList();
  List<OrderModel> get newKitchenOrders =>
      _orders.where((o) => o.isPending).toList();
  List<OrderModel> get inProgressKitchenOrders =>
      _orders.where((o) => o.isProcessing).toList();

  /// Combined active kitchen preparation queue (both `pending` & `diproses`)
  /// sorted oldest-first (FIFO) so cards never jump around during updates.
  List<OrderModel> get kitchenProcessingOrders {
    final list = _orders.where((o) => o.isPending || o.isProcessing).toList();
    list.sort((a, b) {
      final cmp = a.createdAt.compareTo(b.createdAt);
      return cmp != 0 ? cmp : a.id.compareTo(b.id);
    });
    return list;
  }

  List<OrderModel> get readyKitchenOrders {
    final list = _orders.where((o) => o.isReady).toList();
    list.sort((a, b) {
      final cmp = a.createdAt.compareTo(b.createdAt);
      return cmp != 0 ? cmp : a.id.compareTo(b.id);
    });
    return list;
  }
  List<OrderModel> get deliveringOrders =>
      _orders.where((o) => o.isDelivering).toList();
  List<OrderModel> get completedOrders =>
      _orders.where((o) => o.isCompleted).toList();

  int get activeTicketsCount =>
      newKitchenOrders.length + inProgressKitchenOrders.length;
  List<OrderModel> get activeOrders =>
      _orders.where((o) => !o.isCompleted && !o.isCancelled).toList();

  OrderProvider() {
    init();
  }

  void _applyOrdersList(List<OrderModel> nextOrders) {
    _orders = nextOrders;
    final activeIds = _orders.map((o) => o.id).toSet();
    _sessionCustomerOrderIds.removeWhere((id) => !activeIds.contains(id));
    if (_incomingAlertOrder != null) {
      final refreshedAlert = _orders
          .where((o) => o.id == _incomingAlertOrder!.id)
          .firstOrNull;
      if (refreshedAlert == null ||
          (!refreshedAlert.isPending && !refreshedAlert.isProcessing)) {
        _incomingAlertOrder = null;
      } else {
        _incomingAlertOrder = refreshedAlert;
      }
    }
  }

  Future<void> init() async {
    _isLoading = true;
    notifyListeners();

    _applyOrdersList(
      await _service.fetchOrders(
        filterCustomerId: AuthService.instance.currentProfile?.id,
        filterCustomerName: AuthService.instance.currentProfile?.fullName,
      ),
    );
    _lastSyncedProfileId = AuthService.instance.currentProfile?.id;
    _isLoading = false;
    notifyListeners();

    _ordersSubscription?.cancel();
    _ordersSubscription = _service.ordersStream.listen((updatedList) {
      final previousItemsByOrder = {
        for (final prev in _orders)
          if (prev.items.isNotEmpty) prev.id: prev.items,
      };
      _applyOrdersList(
        updatedList.map((incoming) {
          if (incoming.items.isEmpty &&
              previousItemsByOrder.containsKey(incoming.id)) {
            return incoming.copyWith(items: previousItemsByOrder[incoming.id]);
          }
          return incoming;
        }).toList(),
      );
      notifyListeners();
    });

    _alertSubscription?.cancel();
    _alertSubscription = _service.newOrderAlertStream.listen((newOrder) {
      _incomingAlertOrder = newOrder;
      if (_soundEnabled) {
        SoundService.playOrderChime();
      }
      notifyListeners();
    });

    if (_profileListener == null) {
      _profileListener = () {
        if (AuthService.instance.profileNotifier.value == null) {
          _sessionCustomerOrderIds.clear();
          _incomingAlertOrder = null;
          _lastSyncedProfileId = null;
          notifyListeners();
        }
      };
      AuthService.instance.profileNotifier.addListener(_profileListener!);
    }
  }

  void clearCustomerSession() {
    _sessionCustomerOrderIds.clear();
    _lastSyncedProfileId = null;
    notifyListeners();
  }

  Future<void> syncAfterLogin(ProfileModel? profile) async {
    _sessionCustomerOrderIds.clear();
    _errorMessage = null;
    _isLoading = true;
    notifyListeners();

    await _service.syncPendingData();
    _applyOrdersList(
      await _service.fetchOrders(
        filterCustomerId: profile?.id,
        filterCustomerName: profile?.fullName,
      ),
    );
    _lastSyncedProfileId = profile?.id;

    _isLoading = false;
    notifyListeners();
  }

  void toggleSoundAlert() {
    _soundEnabled = !_soundEnabled;
    notifyListeners();
  }

  void dismissAlert() {
    _incomingAlertOrder = null;
    notifyListeners();
  }

  Future<void> refreshOrders({String? customerId, String? customerName}) async {
    _errorMessage = null;
    _isLoading = true;
    notifyListeners();
    try {
      await _service.syncPendingData();
      final activeProfile = AuthService.instance.currentProfile;
      _applyOrdersList(
        await _service.fetchOrders(
          filterCustomerId: customerId ?? activeProfile?.id,
          filterCustomerName: customerName ?? activeProfile?.fullName,
        ),
      );
      if (customerId != null || activeProfile != null) {
        _lastSyncedProfileId = customerId ?? activeProfile?.id;
      }
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Optimistically promotes a paid digital order from `menunggu_validasi`
  /// directly to `diproses` (Kitchen PROSES tab) without requiring Kasir validation.
  void markOrderPaidLocally(String orderId) {
    final idx = _orders.indexWhere((o) => o.id == orderId);
    if (idx == -1) return;
    final updated = _orders[idx].copyWith(
      status: _orders[idx].isWaitingValidation
          ? OrderStatuses.processing
          : _orders[idx].status,
      paymentStatus: 'paid',
      paidAt: _orders[idx].paidAt ?? DateTime.now(),
      updatedAt: DateTime.now(),
    );
    _orders[idx] = updated;
    unawaited(LocalSyncStore.instance.upsertOrder(updated, isSynced: 1));
    notifyListeners();
  }

  /// Marks an order as validated by Kasir locally (moving it out of
  /// `menunggu_validasi` into `pending` / kitchen queue).
  void markOrderValidatedLocally(
    String orderId, {
    String nextStatus = OrderStatuses.pending,
  }) {
    final idx = _orders.indexWhere((o) => o.id == orderId);
    if (idx == -1) return;
    _orders[idx] = _orders[idx].copyWith(
      status: nextStatus,
      paymentStatus: 'paid',
      paidAt: _orders[idx].paidAt ?? DateTime.now(),
      updatedAt: DateTime.now(),
    );
    notifyListeners();
  }

  Future<bool> updateStatus(String orderId, String newStatus) async {
    _errorMessage = null;
    // Optimistically update local state so Antrean & Dapur react immediately without stale cards
    final idx = _orders.indexWhere((o) => o.id == orderId);
    OrderModel? previousOrder;
    if (idx != -1) {
      previousOrder = _orders[idx];
      _orders[idx] = _orders[idx].copyWith(
        status: newStatus,
        updatedAt: DateTime.now(),
      );
      notifyListeners();
    }

    final success = await _service.updateOrderStatus(orderId, newStatus);
    if (success) {
      if (_incomingAlertOrder?.id == orderId &&
          newStatus != OrderStatuses.pending) {
        _incomingAlertOrder = null;
      }
      SoundService.playSuccessChime();
      notifyListeners();
    } else {
      _errorMessage =
          _service.lastOrderError ?? 'Gagal memperbarui status pesanan.';
      if (previousOrder != null) {
        final rollbackIdx = _orders.indexWhere((o) => o.id == orderId);
        if (rollbackIdx != -1) {
          _orders[rollbackIdx] = previousOrder;
        }
      }
      notifyListeners();
    }
    return success;
  }

  Future<bool> toggleItemChecklist(
    String orderId,
    String itemId,
    bool currentVal,
  ) async {
    final nextVal = !currentVal;
    final idx = _orders.indexWhere((o) => o.id == orderId);
    OrderModel? previousOrder;
    if (idx != -1) {
      previousOrder = _orders[idx];
      final updatedItems = LocalSyncStore.sortOrderItems(
        previousOrder.items
            .map(
              (item) => item.id == itemId
                  ? item.copyWith(isCompleted: nextVal)
                  : item,
            )
            .toList(),
      );
      _orders[idx] = previousOrder.copyWith(items: updatedItems);
      notifyListeners();
    }
    final ok = await _service.toggleOrderItemCompleted(
      orderId,
      itemId,
      nextVal,
    );
    if (!ok && previousOrder != null) {
      final rollbackIdx = _orders.indexWhere((o) => o.id == orderId);
      if (rollbackIdx != -1) {
        _orders[rollbackIdx] = previousOrder;
        notifyListeners();
      }
    }
    return ok;
  }

  /// Completes kitchen preparation atomically: transitions status to
  /// [OrderStatuses.ready] first (so incoming Realtime `order_items` events
  /// never bounce the ticket back to PROSES) and marks all items completed.
  Future<bool> completeKitchenOrder(String orderId) async {
    final idx = _orders.indexWhere((o) => o.id == orderId);
    OrderModel? previousOrder;
    if (idx != -1) {
      previousOrder = _orders[idx];
      final completedItems = LocalSyncStore.sortOrderItems(
        previousOrder.items
            .map((item) => item.copyWith(isCompleted: true))
            .toList(),
      );
      _orders[idx] = previousOrder.copyWith(
        status: OrderStatuses.ready,
        items: completedItems,
        updatedAt: DateTime.now(),
      );
      notifyListeners();
    }

    final ok = await updateStatus(orderId, OrderStatuses.ready);
    if (ok) {
      unawaited(_service.markAllOrderItemsCompleted(orderId));
      return true;
    }

    if (previousOrder != null) {
      final rollbackIdx = _orders.indexWhere((o) => o.id == orderId);
      if (rollbackIdx != -1) {
        _orders[rollbackIdx] = previousOrder;
        notifyListeners();
      }
    }
    return false;
  }

  static String _normalizePersonName(String? raw) {
    if (raw == null || raw.trim().isEmpty) return '';
    return raw
        .replaceAll(
          RegExp(r'\s*\((Pelanggan|Guest)\)\s*', caseSensitive: false),
          ' ',
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .toLowerCase();
  }

  List<OrderModel> getCustomerOrders({
    String? customerId,
    String? customerName,
    String? customerEmail,
  }) {
    final normalizedProfileName = _normalizePersonName(customerName);
    final isGenericProfileName =
        normalizedProfileName.isEmpty ||
        normalizedProfileName == 'pelanggan' ||
        normalizedProfileName == 'tamu' ||
        normalizedProfileName == 'guest';

    final normalizedProfileEmail = (customerEmail ?? '').trim().toLowerCase();
    final isUsableProfileEmail =
        normalizedProfileEmail.contains('@') &&
        !normalizedProfileEmail.endsWith('@coffi.com');

    return _orders.where((o) {
      if (_sessionCustomerOrderIds.contains(o.id)) return true;
      if (customerId != null &&
          customerId.isNotEmpty &&
          o.customerId == customerId) {
        return true;
      }
      if (isUsableProfileEmail) {
        final orderEmail = (o.customerEmail ?? '').trim().toLowerCase();
        if (orderEmail.isNotEmpty && orderEmail == normalizedProfileEmail) {
          return true;
        }
      }
      if (LocalSyncStore.instance.isOrderOwnedBy(
        o.id,
        customerId: customerId,
        email: customerEmail,
      )) {
        return true;
      }
      final hasDifferentExplicitOwner =
          o.customerId != null &&
          o.customerId!.isNotEmpty &&
          customerId != null &&
          customerId.isNotEmpty &&
          o.customerId != customerId;
      if (!hasDifferentExplicitOwner && !isGenericProfileName) {
        final orderName = _normalizePersonName(o.customerName);
        if (orderName.isNotEmpty && orderName == normalizedProfileName) {
          return true;
        }
      }
      return false;
    }).toList();
  }

  Future<OrderModel?> checkout({
    required String orderType,
    String? tableId,
    String? tableNumber,
    String? customerId,
    String? customerName,
    String? customerEmail,
    String? customerPhone,
    String? deliveryAddress,
    String? cashierId,
    String? cashierName,
    required List<dynamic> items,
    required String paymentMethod,
    required double amountPaid,
    required double changeAmount,
    String? referenceNumber,
    String? generalNotes,
    String initialStatus = OrderStatuses.pending,
    String? initialPaymentStatus,
    bool awaitRemotePush = false,
  }) async {
    _errorMessage = null;
    _isLoading = true;
    notifyListeners();

    try {
      final order = await _service.createOrder(
        orderType: orderType,
        tableId: tableId,
        tableNumber: tableNumber,
        customerId: customerId,
        customerName: customerName,
        customerEmail: customerEmail,
        customerPhone: customerPhone,
        deliveryAddress: deliveryAddress,
        cashierId: cashierId,
        cashierName: cashierName,
        items: items.cast(),
        paymentMethod: paymentMethod,
        amountPaid: amountPaid,
        changeAmount: changeAmount,
        referenceNumber: referenceNumber,
        generalNotes: generalNotes,
        initialStatus: initialStatus,
        initialPaymentStatus: initialPaymentStatus,
        awaitRemotePush: awaitRemotePush,
      );

      if (order != null) {
        if (cashierId == null ||
            initialStatus == OrderStatuses.waitingValidation) {
          _sessionCustomerOrderIds.add(order.id);
        }
        if (!_orders.any((o) => o.id == order.id)) {
          _orders = [order, ..._orders];
        }
      } else {
        _errorMessage =
            _service.lastOrderError ?? 'Gagal membuat pesanan. Coba lagi.';
      }
      return order;
    } catch (e) {
      _errorMessage = 'Gagal membuat pesanan: $e';
      return null;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> createCustomerOrder({
    required CartProvider cart,
    ProfileModel? customerProfile,
  }) async {
    final order = await checkout(
      orderType: cart.orderType,
      tableId: cart.selectedTable?.id,
      tableNumber: cart.selectedTable?.tableNumber,
      customerId:
          customerProfile?.id ??
          AuthService.instance.currentProfile?.id ??
          _service.currentAuthUserId,
      customerName: cart.customerName.isNotEmpty
          ? cart.customerName
          : customerProfile?.fullName,
      customerPhone: cart.customerPhone,
      deliveryAddress: cart.deliveryAddress,
      cashierId: null,
      cashierName: 'Self-Order (Pelanggan)',
      items: cart.items,
      paymentMethod: 'cashless',
      amountPaid: cart.totalAmount,
      changeAmount: 0,
      generalNotes: cart.generalNotes,
      initialStatus: OrderStatuses.waitingValidation,
    );
    return order != null;
  }

  @override
  void dispose() {
    _ordersSubscription?.cancel();
    _alertSubscription?.cancel();
    if (_profileListener != null) {
      AuthService.instance.profileNotifier.removeListener(_profileListener!);
    }
    super.dispose();
  }
}
