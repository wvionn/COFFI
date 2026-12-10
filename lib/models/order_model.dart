import '../core/constants/order_status.dart';
import '../services/store_settings_service.dart';
import 'order_item_model.dart';

class OrderModel {
  final String id;
  final String invoiceNumber;
  final String orderType; // 'dine_in', 'takeaway', 'delivery'
  final String? tableId;
  final String? tableNumber;
  final int? queueNumber;
  final String? customerId;
  final String? customerName;
  final String? customerEmail;
  final String? customerPhone;
  final String? deliveryAddress;
  final String? cashierId;
  final String? cashierName;
  final String
  status; // 'menunggu_validasi', 'pending', 'diproses', 'siap', 'dikirim', 'selesai', 'dibatalkan'
  final double subtotalAmount;
  final double taxAmount; // Pajak (PB1 / PPN) sesuai konfigurasi Admin
  final double? taxRate;
  final String? taxLabel;
  final double totalAmount;
  final double totalHpp;
  final String? notes;
  final DateTime createdAt;
  final DateTime? updatedAt;
  final List<OrderItemModel> items;
  final String?
  paymentMethod; // 'cash', 'qris', 'transfer', 'cashless' (resolved from payments table)
  final String? paymentStatus; // 'pending', 'paid', 'failed', 'refunded'
  final String? midtransOrderId;
  final String? paymentReference;
  final DateTime? paidAt;
  final int isSynced; // 0 = pending local sync, 1 = synced with Supabase

  OrderModel({
    required this.id,
    required this.invoiceNumber,
    this.orderType = 'dine_in',
    this.tableId,
    this.tableNumber,
    this.queueNumber,
    this.customerId,
    this.customerName,
    this.customerEmail,
    this.customerPhone,
    this.deliveryAddress,
    this.cashierId,
    this.cashierName,
    this.status = OrderStatuses.pending,
    required this.subtotalAmount,
    this.taxAmount = 0.0,
    this.taxRate,
    this.taxLabel,
    required this.totalAmount,
    this.totalHpp = 0.0,
    this.notes,
    required this.createdAt,
    this.updatedAt,
    this.items = const [],
    this.paymentMethod,
    this.paymentStatus,
    this.midtransOrderId,
    this.paymentReference,
    this.paidAt,
    this.isSynced = 1,
  });

  String get effectiveTaxLabel {
    final cleanLabel = taxLabel?.trim();
    if (cleanLabel != null && cleanLabel.isNotEmpty) {
      if (taxRate != null) {
        final r = taxRate! % 1 == 0
            ? taxRate!.toInt().toString()
            : taxRate!.toStringAsFixed(1);
        return '$cleanLabel ($r%)';
      }
      return cleanLabel;
    }
    if (subtotalAmount > 0 && taxAmount > 0) {
      final inferredPct = (taxAmount / subtotalAmount) * 100.0;
      final rounded = (inferredPct - inferredPct.round()).abs() < 0.05
          ? inferredPct.round().toString()
          : inferredPct.toStringAsFixed(1);
      return '${StoreSettingsService.instance.taxLabel} ($rounded%)';
    }
    return StoreSettingsService.instance.taxDisplayLabel;
  }

  bool get needsSync => isSynced == 0;

  bool get isDineIn => orderType == 'dine_in';
  bool get isTakeaway => orderType == 'takeaway';
  bool get isDelivery => orderType == 'delivery';

  /// Formats daily queue number (`#01`, `#05`, etc.) from explicit backend
  /// `queue_number` or trailing digits of `invoiceNumber` (e.g. INV/.../0005 -> #05).
  String get displayQueueNumber {
    if (queueNumber != null && queueNumber! > 0) {
      return '#${queueNumber.toString().padLeft(2, '0')}';
    }
    final match = RegExp(r'(\d+)$').firstMatch(invoiceNumber.trim());
    if (match != null) {
      final parsed = int.tryParse(match.group(1)!);
      if (parsed != null && parsed > 0) {
        return '#${parsed.toString().padLeft(2, '0')}';
      }
    }
    return '#01';
  }

  String get orderTypeLabel =>
      isDelivery ? 'Delivery' : (isTakeaway ? 'Take Away' : 'Dine In');

  String get normalizedStatus => OrderStatuses.normalize(status);

  bool get isWaitingValidation =>
      normalizedStatus == OrderStatuses.waitingValidation;
  bool get isPending => normalizedStatus == OrderStatuses.pending;
  bool get isProcessing => normalizedStatus == OrderStatuses.processing;
  bool get isReady => normalizedStatus == OrderStatuses.ready;
  bool get isDelivering => normalizedStatus == OrderStatuses.delivering;
  bool get isCompleted => normalizedStatus == OrderStatuses.completed;
  bool get isCancelled => normalizedStatus == OrderStatuses.cancelled;

  String get resolvedPaymentMethod {
    final raw = paymentMethod?.trim().toLowerCase();
    if (raw != null && raw.isNotEmpty) return raw;
    if (cashierName?.toLowerCase().contains('self-order') == true) {
      return 'qris';
    }
    return 'cash';
  }

  bool get isCashPayment => resolvedPaymentMethod == 'cash';
  bool get isQrisOrDigitalPayment => !isCashPayment;

  String get normalizedPaymentStatus {
    final raw = (paymentStatus ?? '').trim().toLowerCase();
    if (raw.isNotEmpty) return raw;
    if (!isWaitingValidation && !isCancelled) return 'paid';
    return 'pending';
  }

  bool get isPaymentPaid => normalizedPaymentStatus == 'paid';
  bool get isPaymentFailed =>
      normalizedPaymentStatus == 'failed' ||
      normalizedPaymentStatus == 'refunded';
  bool get isPaymentPending => !isPaymentPaid && !isPaymentFailed;

  String? get effectivePaymentReference {
    final mt = (midtransOrderId ?? '').trim();
    if (mt.isNotEmpty) return mt;
    final ref = (paymentReference ?? '').trim();
    if (ref.isNotEmpty) return ref;
    return null;
  }

  String get paymentMethodLabel {
    switch (resolvedPaymentMethod) {
      case 'qris':
      case 'cashless':
        return 'QRIS';
      case 'transfer':
        return 'Transfer';
      default:
        return 'Cash';
    }
  }

  Duration get elapsedDuration {
    final diff = DateTime.now().difference(createdAt.toLocal());
    return diff.isNegative ? Duration.zero : diff;
  }

  int get elapsedMinutes => elapsedDuration.inMinutes;

  String get elapsedTimeString {
    final diff = elapsedDuration;
    final minutes = diff.inMinutes.toString().padLeft(2, '0');
    final seconds = (diff.inSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  static DateTime parseTimestampToLocal(dynamic val) {
    if (val == null) return DateTime.now();
    if (val is DateTime) return val.toLocal();
    var raw = val.toString().trim();
    if (raw.isEmpty) return DateTime.now();

    final spaceDtMatch = RegExp(
      r'^(\d{4}-\d{2}-\d{2})\s+(\d{2}:\d{2}:\d{2}.*)$',
    ).firstMatch(raw);
    if (spaceDtMatch != null) {
      raw = '${spaceDtMatch.group(1)}T${spaceDtMatch.group(2)}';
    }

    final hasTimezoneSuffix = RegExp(
      r'(Z|[+-]\d{2}(:?\d{2})?)$',
      caseSensitive: false,
    ).hasMatch(raw);
    if (!hasTimezoneSuffix) {
      raw = '${raw}Z';
    }
    return DateTime.tryParse(raw)?.toLocal() ?? DateTime.now();
  }

  factory OrderModel.fromMap(
    Map<String, dynamic> map, {
    List<OrderItemModel>? items,
    String? paymentMethod,
    String? paymentStatus,
    String? midtransOrderId,
    String? paymentReference,
    DateTime? paidAt,
  }) {
    final rawSynced = map['is_synced'];
    final synced = rawSynced == null
        ? 1
        : (rawSynced is bool
              ? (rawSynced ? 1 : 0)
              : ((rawSynced as num?)?.toInt() == 0 ? 0 : 1));

    final rawEmbedded = map['items'] ?? map['order_items'];
    final embeddedItems =
        items ??
        ((rawEmbedded is List)
            ? rawEmbedded
                  .whereType<Map>()
                  .map(
                    (e) => OrderItemModel.fromMap(Map<String, dynamic>.from(e)),
                  )
                  .toList()
            : <OrderItemModel>[]);

    return OrderModel(
      id: map['id']?.toString() ?? '',
      invoiceNumber:
          (map['invoice_number'] ?? map['order_number'])?.toString() ?? '',
      orderType: map['order_type']?.toString().toLowerCase() ?? 'dine_in',
      tableId: map['table_id']?.toString(),
      tableNumber: map['table_number']?.toString(),
      queueNumber: (map['queue_number'] as num?)?.toInt(),
      customerId: (map['customer_id'] ?? map['user_id'])?.toString(),
      customerName: map['customer_name']?.toString(),
      customerEmail: map['customer_email']?.toString(),
      customerPhone: map['customer_phone']?.toString(),
      deliveryAddress: map['delivery_address']?.toString(),
      cashierId: map['cashier_id']?.toString(),
      cashierName: map['cashier_name']?.toString(),
      status: map['status']?.toString().trim().isNotEmpty == true
          ? OrderStatuses.normalize(map['status'].toString())
          : OrderStatuses.pending,
      subtotalAmount:
          ((map['subtotal_amount'] ?? map['subtotal']) as num?)?.toDouble() ??
          0.0,
      taxAmount: ((map['tax_amount'] ?? map['tax']) as num?)?.toDouble() ?? 0.0,
      taxRate: (map['tax_rate'] as num?)?.toDouble(),
      taxLabel: map['tax_label']?.toString(),
      totalAmount:
          ((map['total_amount'] ?? map['total_price'] ?? map['grand_total'])
                  as num?)
              ?.toDouble() ??
          0.0,
      totalHpp: (map['total_hpp'] as num?)?.toDouble() ?? 0.0,
      notes: map['notes']?.toString(),
      createdAt: parseTimestampToLocal(map['created_at']),
      updatedAt: map['updated_at'] != null
          ? parseTimestampToLocal(map['updated_at'])
          : null,
      items: embeddedItems,
      paymentMethod: paymentMethod ?? map['payment_method']?.toString(),
      paymentStatus: paymentStatus ?? map['payment_status']?.toString(),
      midtransOrderId: midtransOrderId ?? map['midtrans_order_id']?.toString(),
      paymentReference:
          paymentReference ?? map['payment_reference']?.toString(),
      paidAt:
          paidAt ??
          (map['paid_at'] != null
              ? parseTimestampToLocal(map['paid_at'])
              : null),
      isSynced: synced,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'invoice_number': invoiceNumber,
      'order_type': orderType,
      'table_id': tableId,
      'table_number': tableNumber,
      if (queueNumber != null && queueNumber! > 0) 'queue_number': queueNumber,
      'customer_id': customerId,
      'customer_name': customerName,
      if (customerEmail != null && customerEmail!.trim().isNotEmpty)
        'customer_email': customerEmail!.trim(),
      'delivery_address': deliveryAddress,
      'cashier_id': cashierId,
      'cashier_name': cashierName,
      'status': status,
      'subtotal_amount': subtotalAmount,
      'tax_amount': taxAmount,
      'total_amount': totalAmount,
      'total_hpp': totalHpp,
      'notes': notes,
      'created_at': createdAt.toUtc().toIso8601String(),
      'updated_at': updatedAt?.toUtc().toIso8601String(),
    };
  }

  Map<String, dynamic> toLocalMap() {
    return {
      ...toMap(),
      'customer_phone': customerPhone,
      'tax_rate': taxRate,
      'tax_label': taxLabel,
      'payment_method': paymentMethod,
      'payment_status': paymentStatus,
      'midtrans_order_id': midtransOrderId,
      'payment_reference': paymentReference,
      if (paidAt != null) 'paid_at': paidAt!.toUtc().toIso8601String(),
      'queue_number': queueNumber,
      'items': items.map((i) => i.toLocalMap()).toList(),
      'is_synced': isSynced,
    };
  }

  OrderModel copyWith({
    String? id,
    String? invoiceNumber,
    String? orderType,
    String? tableId,
    String? tableNumber,
    int? queueNumber,
    String? customerId,
    String? customerName,
    String? customerEmail,
    String? customerPhone,
    String? deliveryAddress,
    String? cashierId,
    String? cashierName,
    String? status,
    double? subtotalAmount,
    double? taxAmount,
    double? taxRate,
    String? taxLabel,
    double? totalAmount,
    double? totalHpp,
    String? notes,
    DateTime? createdAt,
    DateTime? updatedAt,
    List<OrderItemModel>? items,
    String? paymentMethod,
    String? paymentStatus,
    String? midtransOrderId,
    String? paymentReference,
    DateTime? paidAt,
    int? isSynced,
  }) {
    return OrderModel(
      id: id ?? this.id,
      invoiceNumber: invoiceNumber ?? this.invoiceNumber,
      orderType: orderType ?? this.orderType,
      tableId: tableId ?? this.tableId,
      tableNumber: tableNumber ?? this.tableNumber,
      queueNumber: queueNumber ?? this.queueNumber,
      customerId: customerId ?? this.customerId,
      customerName: customerName ?? this.customerName,
      customerEmail: customerEmail ?? this.customerEmail,
      customerPhone: customerPhone ?? this.customerPhone,
      deliveryAddress: deliveryAddress ?? this.deliveryAddress,
      cashierId: cashierId ?? this.cashierId,
      cashierName: cashierName ?? this.cashierName,
      status: status ?? this.status,
      subtotalAmount: subtotalAmount ?? this.subtotalAmount,
      taxAmount: taxAmount ?? this.taxAmount,
      taxRate: taxRate ?? this.taxRate,
      taxLabel: taxLabel ?? this.taxLabel,
      totalAmount: totalAmount ?? this.totalAmount,
      totalHpp: totalHpp ?? this.totalHpp,
      notes: notes ?? this.notes,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      items: items ?? this.items,
      paymentMethod: paymentMethod ?? this.paymentMethod,
      paymentStatus: paymentStatus ?? this.paymentStatus,
      midtransOrderId: midtransOrderId ?? this.midtransOrderId,
      paymentReference: paymentReference ?? this.paymentReference,
      paidAt: paidAt ?? this.paidAt,
      isSynced: isSynced ?? this.isSynced,
    );
  }
}
