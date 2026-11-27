class PaymentModel {
  final String id;
  final String orderId;
  final String paymentMethod; // 'cash', 'qris', 'transfer'
  final double amountPaid;
  final double changeAmount;
  final String paymentStatus; // 'paid', 'pending', 'refunded'
  final String? referenceNumber;
  final DateTime paidAt;
  final int isSynced; // 0 = pending local sync, 1 = synced with Supabase

  PaymentModel({
    required this.id,
    required this.orderId,
    required this.paymentMethod,
    required this.amountPaid,
    this.changeAmount = 0.0,
    this.paymentStatus = 'paid',
    this.referenceNumber,
    required this.paidAt,
    this.isSynced = 1,
  });

  bool get isCash => paymentMethod == 'cash';
  bool get isQris => paymentMethod == 'qris';
  bool get isTransfer => paymentMethod == 'transfer';
  bool get needsSync => isSynced == 0;

  factory PaymentModel.fromMap(Map<String, dynamic> map) {
    DateTime parseDate(dynamic val) {
      if (val == null) return DateTime.now();
      if (val is DateTime) return val;
      return DateTime.tryParse(val.toString()) ?? DateTime.now();
    }

    final rawSynced = map['is_synced'];
    final synced = rawSynced == null
        ? 1
        : (rawSynced is bool
              ? (rawSynced ? 1 : 0)
              : ((rawSynced as num?)?.toInt() == 0 ? 0 : 1));

    return PaymentModel(
      id: map['id']?.toString() ?? '',
      orderId: map['order_id']?.toString() ?? '',
      paymentMethod: map['payment_method']?.toString().toLowerCase() ?? 'cash',
      amountPaid: (map['amount_paid'] as num?)?.toDouble() ?? 0.0,
      changeAmount: (map['change_amount'] as num?)?.toDouble() ?? 0.0,
      paymentStatus: map['payment_status']?.toString().toLowerCase() ?? 'paid',
      referenceNumber: map['reference_number']?.toString(),
      paidAt: parseDate(map['paid_at'] ?? map['created_at']),
      isSynced: synced,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'order_id': orderId,
      'payment_method': paymentMethod,
      'amount_paid': amountPaid,
      'change_amount': changeAmount,
      'payment_status': paymentStatus,
      'reference_number': referenceNumber,
      'paid_at': paidAt.toIso8601String(),
    };
  }

  Map<String, dynamic> toLocalMap() {
    return {...toMap(), 'is_synced': isSynced};
  }

  PaymentModel copyWith({
    String? id,
    String? orderId,
    String? paymentMethod,
    double? amountPaid,
    double? changeAmount,
    String? paymentStatus,
    String? referenceNumber,
    DateTime? paidAt,
    int? isSynced,
  }) {
    return PaymentModel(
      id: id ?? this.id,
      orderId: orderId ?? this.orderId,
      paymentMethod: paymentMethod ?? this.paymentMethod,
      amountPaid: amountPaid ?? this.amountPaid,
      changeAmount: changeAmount ?? this.changeAmount,
      paymentStatus: paymentStatus ?? this.paymentStatus,
      referenceNumber: referenceNumber ?? this.referenceNumber,
      paidAt: paidAt ?? this.paidAt,
      isSynced: isSynced ?? this.isSynced,
    );
  }
}
