import 'order_model.dart';

class PaymentModel {
  final String id;
  final String orderId;
  final String paymentMethod; // 'cash', 'qris', 'transfer'
  final double amountPaid;
  final double changeAmount;
  final String paymentStatus; // 'paid', 'pending', 'refunded', 'failed'
  final String? referenceNumber;
  final String? midtransTransactionId;
  final String? midtransOrderId;
  final String? qrString;
  final String? qrUrl;
  final String? vaNumber;
  final String? bankName;
  final DateTime? expiresAt;
  final DateTime? invoiceEmailedAt;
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
    this.midtransTransactionId,
    this.midtransOrderId,
    this.qrString,
    this.qrUrl,
    this.vaNumber,
    this.bankName,
    this.expiresAt,
    this.invoiceEmailedAt,
    required this.paidAt,
    this.isSynced = 1,
  });

  bool get isCash => paymentMethod == 'cash';
  bool get isQris => paymentMethod == 'qris';
  bool get isTransfer => paymentMethod == 'transfer';
  bool get isPaid => paymentStatus == 'paid';
  bool get needsSync => isSynced == 0;

  factory PaymentModel.fromMap(Map<String, dynamic> map) {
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
      midtransTransactionId: map['midtrans_transaction_id']?.toString(),
      midtransOrderId: map['midtrans_order_id']?.toString(),
      qrString: map['qr_string']?.toString(),
      qrUrl: map['qr_url']?.toString(),
      vaNumber: map['va_number']?.toString(),
      bankName: map['bank_name']?.toString(),
      expiresAt: map['expires_at'] != null
          ? OrderModel.parseTimestampToLocal(map['expires_at'])
          : null,
      invoiceEmailedAt: map['invoice_emailed_at'] != null
          ? OrderModel.parseTimestampToLocal(map['invoice_emailed_at'])
          : null,
      paidAt: OrderModel.parseTimestampToLocal(
        map['paid_at'] ?? map['created_at'],
      ),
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
      if (midtransTransactionId != null)
        'midtrans_transaction_id': midtransTransactionId,
      if (midtransOrderId != null) 'midtrans_order_id': midtransOrderId,
      if (qrString != null) 'qr_string': qrString,
      if (qrUrl != null) 'qr_url': qrUrl,
      if (vaNumber != null) 'va_number': vaNumber,
      if (bankName != null) 'bank_name': bankName,
      if (expiresAt != null) 'expires_at': expiresAt!.toUtc().toIso8601String(),
      if (invoiceEmailedAt != null)
        'invoice_emailed_at': invoiceEmailedAt!.toUtc().toIso8601String(),
      'paid_at': paidAt.toUtc().toIso8601String(),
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
    String? midtransTransactionId,
    String? midtransOrderId,
    String? qrString,
    String? qrUrl,
    String? vaNumber,
    String? bankName,
    DateTime? expiresAt,
    DateTime? invoiceEmailedAt,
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
      midtransTransactionId:
          midtransTransactionId ?? this.midtransTransactionId,
      midtransOrderId: midtransOrderId ?? this.midtransOrderId,
      qrString: qrString ?? this.qrString,
      qrUrl: qrUrl ?? this.qrUrl,
      vaNumber: vaNumber ?? this.vaNumber,
      bankName: bankName ?? this.bankName,
      expiresAt: expiresAt ?? this.expiresAt,
      invoiceEmailedAt: invoiceEmailedAt ?? this.invoiceEmailedAt,
      paidAt: paidAt ?? this.paidAt,
      isSynced: isSynced ?? this.isSynced,
    );
  }
}
