class StockMovementModel {
  final String id;
  final String productId;
  final String productName;
  final String type; // 'in', 'out', 'adjustment' (normalized from 'sale'/'restock')
  final int quantity; // signed delta: negative for 'out', positive for 'in'
  final int stockBefore;
  final int stockAfter;
  final String? referenceId; // order_id or adjustment reference
  final String? notes;
  final String? actorId;
  final String? actorName;
  final DateTime createdAt;
  final int isSynced; // 0 = pending local sync, 1 = synced with Supabase

  StockMovementModel({
    required this.id,
    required this.productId,
    required this.productName,
    required this.type,
    required this.quantity,
    required this.stockBefore,
    required this.stockAfter,
    this.referenceId,
    this.notes,
    this.actorId,
    this.actorName,
    required this.createdAt,
    this.isSynced = 1,
  });

  bool get isIn => type == 'in';
  bool get isOut => type == 'out';
  bool get isAdjustment => type == 'adjustment';
  bool get needsSync => isSynced == 0;
  int get qtyChange => isOut ? -quantity.abs() : (isIn ? quantity.abs() : quantity);

  static String normalizeType(dynamic rawType) {
    final normalized = (rawType ?? 'adjustment').toString().toLowerCase().trim();
    switch (normalized) {
      case 'in':
      case 'restock':
      case 'masuk':
        return 'in';
      case 'out':
      case 'sale':
      case 'keluar':
        return 'out';
      case 'adjustment':
      case 'opname':
      default:
        return 'adjustment';
    }
  }

  static int parseIsSynced(dynamic raw, {int defaultValue = 1}) {
    if (raw == null) return defaultValue;
    if (raw is bool) return raw ? 1 : 0;
    if (raw is num) return raw.toInt() == 0 ? 0 : 1;
    final str = raw.toString().trim().toLowerCase();
    if (str == '0' || str == 'false') return 0;
    if (str == '1' || str == 'true') return 1;
    return defaultValue;
  }

  factory StockMovementModel.fromMap(Map<String, dynamic> map) {
    DateTime parseDate(dynamic val) {
      if (val == null) return DateTime.now();
      if (val is DateTime) return val;
      return DateTime.tryParse(val.toString()) ?? DateTime.now();
    }

    final normalizedType = normalizeType(map['type'] ?? map['movement_type']);
    final rawQty =
        ((map['qty_change'] ?? map['quantity'] ?? map['qty']) as num?)?.toInt() ??
            0;
    final signedQty = normalizedType == 'out' ? -rawQty.abs() : rawQty;

    final productMap = map['products'] is Map ? map['products'] as Map : null;
    final profileMap = map['profiles'] is Map ? map['profiles'] as Map : null;

    return StockMovementModel(
      id: map['id']?.toString() ?? '',
      productId: map['product_id']?.toString() ?? '',
      productName: (map['product_name'] ?? productMap?['name'])
              ?.toString()
              .trim()
              .isNotEmpty ==
          true
          ? (map['product_name'] ?? productMap?['name']).toString().trim()
          : 'Produk',
      type: normalizedType,
      quantity: signedQty,
      stockBefore:
          ((map['stock_before'] ?? map['previous_stock']) as num?)?.toInt() ??
              0,
      stockAfter:
          ((map['stock_after'] ?? map['new_stock']) as num?)?.toInt() ?? 0,
      referenceId: (map['reference_id'] ?? map['order_id'])?.toString(),
      notes: (map['notes'] ?? map['reason'])?.toString(),
      actorId: (map['actor_id'] ?? map['created_by'])?.toString(),
      actorName: (map['actor_name'] ?? profileMap?['full_name'])?.toString(),
      createdAt: parseDate(map['created_at']),
      isSynced: parseIsSynced(map['is_synced'], defaultValue: 1),
    );
  }

  /// Standard Supabase insert/upsert payload matching `public.stock_movements`.
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'product_id': productId,
      'product_name': productName,
      'type': type,
      'quantity': qtyChange,
      'stock_before': stockBefore,
      'stock_after': stockAfter,
      'reference_id': referenceId,
      'notes': notes,
      'created_by': actorId,
      'created_at': createdAt.toIso8601String(),
    };
  }

  /// Extended payload for schemas with `qty_change`, `actor_id`, `actor_name`, `order_id`.
  Map<String, dynamic> toExtendedSupabaseMap() {
    return {
      ...toMap(),
      'qty_change': qtyChange,
      'actor_id': actorId,
      'actor_name': actorName,
      'order_id': type == 'out' ? referenceId : null,
    };
  }

  /// Minimal payload compatible with legacy Supabase `stock_movements` columns.
  Map<String, dynamic> toAltSupabaseMap() {
    return {
      'id': id,
      'product_id': productId,
      'movement_type': type,
      'qty': qtyChange,
      'previous_stock': stockBefore,
      'new_stock': stockAfter,
      'reference_id': referenceId,
      'reason': notes,
      'created_by': actorId,
      'created_at': createdAt.toIso8601String(),
    };
  }

  /// Local persistence payload including `is_synced` 0/1 and actor metadata.
  Map<String, dynamic> toLocalMap() {
    return {
      ...toExtendedSupabaseMap(),
      'is_synced': isSynced,
    };
  }

  StockMovementModel copyWith({
    String? id,
    String? productId,
    String? productName,
    String? type,
    int? quantity,
    int? stockBefore,
    int? stockAfter,
    String? referenceId,
    String? notes,
    String? actorId,
    String? actorName,
    DateTime? createdAt,
    int? isSynced,
  }) {
    return StockMovementModel(
      id: id ?? this.id,
      productId: productId ?? this.productId,
      productName: productName ?? this.productName,
      type: type ?? this.type,
      quantity: quantity ?? this.quantity,
      stockBefore: stockBefore ?? this.stockBefore,
      stockAfter: stockAfter ?? this.stockAfter,
      referenceId: referenceId ?? this.referenceId,
      notes: notes ?? this.notes,
      actorId: actorId ?? this.actorId,
      actorName: actorName ?? this.actorName,
      createdAt: createdAt ?? this.createdAt,
      isSynced: isSynced ?? this.isSynced,
    );
  }
}
