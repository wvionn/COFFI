class OrderItemModel {
  final String id;
  final String orderId;
  final String? productId;
  final String productName;
  final int quantity;
  final double unitPrice;
  final double hpp;
  final double subtotal;
  final String? notes; // e.g. "Dingin, Less Sugar, Es Sedikit"
  final bool isCompleted;
  final String? imageUrl;
  final int isSynced; // 0 = pending local sync, 1 = synced with Supabase

  OrderItemModel({
    required this.id,
    required this.orderId,
    this.productId,
    required this.productName,
    required this.quantity,
    required this.unitPrice,
    this.hpp = 0.0,
    required this.subtotal,
    this.notes,
    this.isCompleted = false,
    this.imageUrl,
    this.isSynced = 1,
  });

  bool get needsSync => isSynced == 0;

  factory OrderItemModel.fromMap(Map<String, dynamic> map) {
    final rawSynced = map['is_synced'];
    final synced = rawSynced == null
        ? 1
        : (rawSynced is bool
              ? (rawSynced ? 1 : 0)
              : ((rawSynced as num?)?.toInt() == 0 ? 0 : 1));
    return OrderItemModel(
      id: map['id']?.toString() ?? '',
      orderId: map['order_id']?.toString() ?? '',
      productId: map['product_id']?.toString(),
      productName: map['product_name']?.toString() ?? 'Item',
      quantity: (map['quantity'] as num?)?.toInt() ?? 1,
      unitPrice: (map['unit_price'] as num?)?.toDouble() ?? 0.0,
      hpp: (map['hpp'] as num?)?.toDouble() ?? 0.0,
      subtotal: (map['subtotal'] as num?)?.toDouble() ?? 0.0,
      notes: map['notes']?.toString(),
      isCompleted: map['is_completed'] == null ? false : (map['is_completed'] as bool),
      imageUrl: map['image_url']?.toString(),
      isSynced: synced,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'order_id': orderId,
      'product_id': productId,
      'product_name': productName,
      'quantity': quantity,
      'unit_price': unitPrice,
      'hpp': hpp,
      'subtotal': subtotal,
      'notes': notes,
      'is_completed': isCompleted,
      'image_url': imageUrl,
    };
  }

  Map<String, dynamic> toLocalMap() {
    return {
      ...toMap(),
      'is_synced': isSynced,
    };
  }

  OrderItemModel copyWith({
    String? id,
    String? orderId,
    String? productId,
    String? productName,
    int? quantity,
    double? unitPrice,
    double? hpp,
    double? subtotal,
    String? notes,
    bool clearNotes = false,
    bool? isCompleted,
    String? imageUrl,
    int? isSynced,
  }) {
    return OrderItemModel(
      id: id ?? this.id,
      orderId: orderId ?? this.orderId,
      productId: productId ?? this.productId,
      productName: productName ?? this.productName,
      quantity: quantity ?? this.quantity,
      unitPrice: unitPrice ?? this.unitPrice,
      hpp: hpp ?? this.hpp,
      subtotal: subtotal ?? this.subtotal,
      notes: clearNotes ? null : (notes ?? this.notes),
      isCompleted: isCompleted ?? this.isCompleted,
      imageUrl: imageUrl ?? this.imageUrl,
      isSynced: isSynced ?? this.isSynced,
    );
  }
}
