import '../core/constants/supabase_config.dart';
import 'order_model.dart';

class ProductModel {
  final String id;
  final String? categoryId;
  final String name;
  final String? description;
  final double price;
  final double costPrice; // HPP
  final int stock;
  final int minStock;
  final bool trackStock;
  final bool isActive;
  final String? imageUrl;
  final String?
  unit; // In-app display unit: 'cup', 'pcs', 'botol', 'pack', 'porsi', 'kg', 'liter'
  final String? barcode; // Product SKU or barcode string
  final int isSynced; // 0 = pending local sync, 1 = synced with Supabase
  final DateTime? updatedAt;

  ProductModel({
    required this.id,
    this.categoryId,
    required this.name,
    this.description,
    required this.price,
    this.costPrice = 0.0,
    this.stock = 0,
    this.minStock = 5,
    this.trackStock = true,
    this.isActive = true,
    this.imageUrl,
    this.unit = 'pcs',
    this.barcode,
    this.isSynced = 1,
    this.updatedAt,
  });

  bool get needsSync => isSynced == 0;

  String get displayUnit {
    final trimmed = unit?.trim();
    if (trimmed != null && trimmed.isNotEmpty) return trimmed;
    return 'pcs';
  }

  double get marginPercentage {
    if (price <= 0) return 0.0;
    return ((price - costPrice) / price) * 100;
  }

  bool get isOutOfStock => trackStock && stock <= 0;
  bool get isLowStock => trackStock && stock > 0 && stock <= minStock;
  bool get canBeSold => isActive && (!trackStock || stock > 0);

  static const List<String> _bundledProductStems = [
    'almond_croissant',
    'butter_croissant',
    'cafe_latte',
    'coffi_aren',
    'dark_choco',
    'french_fries',
    'iced_americano',
    'matcha_latte',
    'nasi_goreng',
    'roti_bakar',
    'royal_thai_tea',
  ];

  static String? _matchBundledProductAsset(String raw) {
    final lower = raw.toLowerCase();
    for (final stem in _bundledProductStems) {
      if (lower == '$stem.png' ||
          lower == '$stem.jpg' ||
          lower == '$stem.jpg.jpg' ||
          lower == 'assets/images/products/$stem.png' ||
          lower == 'assets/images/products/$stem.jpg' ||
          lower == 'assets/images/products/$stem.jpg.jpg' ||
          lower.endsWith('/products/$stem.png') ||
          lower.endsWith('/products/$stem.jpg')) {
        return 'assets/images/products/$stem.png';
      }
    }
    return null;
  }

  static String? _resolveImageUrl(dynamic rawVal) {
    final raw = rawVal?.toString().trim();
    if (raw == null || raw.isEmpty) return null;

    // Prefer fresh bundled studio product assets over legacy bucket screenshot PNGs
    final bundledMatch = _matchBundledProductAsset(raw);
    if (bundledMatch != null) {
      return bundledMatch;
    }

    if (raw.startsWith('http://') || raw.startsWith('https://')) {
      return raw;
    }

    if (raw.startsWith('assets/')) {
      return raw;
    }

    final base = SupabaseConfig.supabaseUrl.trim().replaceAll(
      RegExp(r'/+$'),
      '',
    );
    if (base.isNotEmpty) {
      final cleanPath = raw.replaceFirst(RegExp(r'^/+'), '');
      return cleanPath.startsWith('storage/v1/')
          ? '$base/$cleanPath'
          : '$base/storage/v1/object/public/$cleanPath';
    }

    return raw;
  }

  factory ProductModel.fromMap(Map<String, dynamic> map) {
    final rawSynced = map['is_synced'];
    final synced = rawSynced == null
        ? 1
        : (rawSynced is bool
              ? (rawSynced ? 1 : 0)
              : ((rawSynced as num?)?.toInt() == 0 ? 0 : 1));
    return ProductModel(
      id: map['id']?.toString() ?? '',
      categoryId: map['category_id']?.toString(),
      name: map['name']?.toString() ?? '',
      description: map['description']?.toString(),
      // Support both live Supabase column names (selling_price/purchase_price/current_stock) and standard schema names (price/cost_price/stock)
      price:
          (map['selling_price'] as num?)?.toDouble() ??
          (map['price'] as num?)?.toDouble() ??
          0.0,
      costPrice:
          (map['purchase_price'] as num?)?.toDouble() ??
          (map['cost_price'] as num?)?.toDouble() ??
          0.0,
      stock:
          (map['current_stock'] as num?)?.toInt() ??
          (map['stock'] as num?)?.toInt() ??
          0,
      minStock: (map['min_stock'] as num?)?.toInt() ?? 5,
      trackStock: map['track_stock'] == null
          ? true
          : (map['track_stock'] as bool? ?? true),
      isActive: map['is_active'] == null
          ? true
          : (map['is_active'] as bool? ?? true),
      imageUrl: _resolveImageUrl(map['image_url']),
      unit: (map['unit']?.toString().trim().isNotEmpty ?? false)
          ? map['unit'].toString().trim()
          : 'pcs',
      barcode: map['barcode']?.toString().trim().isNotEmpty == true
          ? map['barcode'].toString().trim()
          : (map['sku']?.toString().trim().isNotEmpty == true
                ? map['sku'].toString().trim()
                : null),
      isSynced: synced,
      updatedAt: map['updated_at'] != null
          ? OrderModel.parseTimestampToLocal(map['updated_at'])
          : null,
    );
  }

  /// Standard schema map matching `supabase/cafeku_all_in_one.sql`.
  Map<String, dynamic> toStandardSupabaseMap({bool includeUnit = false}) {
    return {
      'id': id,
      'category_id': categoryId,
      'name': name,
      'description': description,
      'price': price,
      'cost_price': costPrice,
      'stock': stock,
      'min_stock': minStock,
      'track_stock': trackStock,
      'is_active': isActive,
      'image_url': imageUrl,
      'barcode': barcode,
      if (includeUnit) 'unit': displayUnit,
    };
  }

  /// Live alternative column schema map (`selling_price`/`purchase_price`/`current_stock`).
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'category_id': categoryId,
      'name': name,
      'description': description,
      'selling_price': price,
      'purchase_price': costPrice,
      'current_stock': stock,
      'min_stock': minStock,
      'is_active': isActive,
      'image_url': imageUrl,
      'barcode': barcode,
    };
  }

  Map<String, dynamic> toLocalMap() {
    return {
      ...toStandardSupabaseMap(includeUnit: true),
      'is_synced': isSynced,
      'updated_at': updatedAt?.toUtc().toIso8601String(),
    };
  }

  ProductModel copyWith({
    String? id,
    String? categoryId,
    String? name,
    String? description,
    double? price,
    double? costPrice,
    int? stock,
    int? minStock,
    bool? trackStock,
    bool? isActive,
    String? imageUrl,
    String? unit,
    String? barcode,
    int? isSynced,
    DateTime? updatedAt,
  }) {
    return ProductModel(
      id: id ?? this.id,
      categoryId: categoryId ?? this.categoryId,
      name: name ?? this.name,
      description: description ?? this.description,
      price: price ?? this.price,
      costPrice: costPrice ?? this.costPrice,
      stock: stock ?? this.stock,
      minStock: minStock ?? this.minStock,
      trackStock: trackStock ?? this.trackStock,
      isActive: isActive ?? this.isActive,
      imageUrl: imageUrl ?? this.imageUrl,
      unit: unit ?? this.unit,
      barcode: barcode ?? this.barcode,
      isSynced: isSynced ?? this.isSynced,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
