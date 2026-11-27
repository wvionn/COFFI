import 'dart:convert';

class ShiftCashOutItem {
  final String id;
  final String note;
  final double amount;
  final String time;

  const ShiftCashOutItem({
    required this.id,
    required this.note,
    required this.amount,
    required this.time,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'note': note,
        'amount': amount,
        'time': time,
      };

  factory ShiftCashOutItem.fromJson(Map<String, dynamic> json) {
    return ShiftCashOutItem(
      id: json['id']?.toString() ?? '',
      note: json['note']?.toString() ?? 'Pengeluaran',
      amount: (json['amount'] as num?)?.toDouble() ?? 0.0,
      time: json['time']?.toString() ?? '00:00',
    );
  }
}

/// Persistent cash drawer shift record synchronized between local device storage
/// (`SharedPreferences` with `is_synced` 0/1) and Supabase `public.shifts`.
class ShiftRecordModel {
  final String id;
  final String? cashierId;
  final String cashierName;
  final DateTime openedAt;
  final DateTime? lastContinuedAt;
  final DateTime? closedAt;
  final double openingCash;
  final double? countedPhysicalCash;
  final List<ShiftCashOutItem> cashOutEntries;
  final String status; // 'active' | 'closed'
  final DateTime updatedAt;
  final int isSynced; // 0 = pending local sync, 1 = synced with Supabase

  const ShiftRecordModel({
    required this.id,
    this.cashierId,
    required this.cashierName,
    required this.openedAt,
    this.lastContinuedAt,
    this.closedAt,
    required this.openingCash,
    this.countedPhysicalCash,
    this.cashOutEntries = const [],
    this.status = 'active',
    required this.updatedAt,
    this.isSynced = 1,
  });

  bool get needsSync => isSynced == 0;
  bool get isClosed => status == 'closed' || closedAt != null;

  factory ShiftRecordModel.fromMap(Map<String, dynamic> map) {
    DateTime parseDate(dynamic val) {
      if (val == null) return DateTime.now();
      if (val is DateTime) return val;
      return DateTime.tryParse(val.toString()) ?? DateTime.now();
    }

    DateTime? parseNullableDate(dynamic val) {
      if (val == null) return null;
      if (val is DateTime) return val;
      return DateTime.tryParse(val.toString());
    }

    dynamic rawEntries = map['cash_out_entries'] ?? map['cash_out'] ?? [];
    if (rawEntries is String && rawEntries.isNotEmpty) {
      try {
        rawEntries = jsonDecode(rawEntries);
      } catch (_) {
        rawEntries = [];
      }
    }
    final parsedEntries = (rawEntries is List ? rawEntries : [])
        .whereType<Map>()
        .map((e) => ShiftCashOutItem.fromJson(Map<String, dynamic>.from(e)))
        .toList();

    final rawSynced = map['is_synced'];
    final synced = rawSynced == null
        ? 1
        : (rawSynced is bool
              ? (rawSynced ? 1 : 0)
              : ((rawSynced as num?)?.toInt() == 0 ? 0 : 1));

    final closedAt = parseNullableDate(map['closed_at']);

    return ShiftRecordModel(
      id: map['id']?.toString() ?? '',
      cashierId: map['cashier_id']?.toString(),
      cashierName: map['cashier_name']?.toString() ?? 'Kasir Outlet',
      openedAt: parseDate(map['opened_at'] ?? map['created_at']),
      lastContinuedAt: parseNullableDate(map['last_continued_at']),
      closedAt: closedAt,
      openingCash: (map['opening_cash'] as num?)?.toDouble() ?? 200000,
      countedPhysicalCash:
          (map['counted_physical_cash'] as num?)?.toDouble(),
      cashOutEntries: parsedEntries,
      status: map['status']?.toString() ??
          (closedAt != null ? 'closed' : 'active'),
      updatedAt: parseDate(map['updated_at'] ?? map['opened_at']),
      isSynced: synced,
    );
  }

  Map<String, dynamic> toMap({bool validCashierUuid = true}) {
    return {
      'id': id,
      'cashier_id': validCashierUuid ? cashierId : null,
      'cashier_name': cashierName,
      'opened_at': openedAt.toIso8601String(),
      'last_continued_at': lastContinuedAt?.toIso8601String(),
      'closed_at': closedAt?.toIso8601String(),
      'opening_cash': openingCash,
      'counted_physical_cash': countedPhysicalCash,
      'cash_out_entries': cashOutEntries.map((e) => e.toJson()).toList(),
      'status': status,
      'updated_at': updatedAt.toIso8601String(),
    };
  }

  Map<String, dynamic> toLocalMap() {
    return {
      ...toMap(validCashierUuid: true),
      'cashier_id': cashierId,
      'is_synced': isSynced,
    };
  }

  ShiftRecordModel copyWith({
    String? id,
    String? cashierId,
    String? cashierName,
    DateTime? openedAt,
    DateTime? lastContinuedAt,
    DateTime? closedAt,
    double? openingCash,
    double? countedPhysicalCash,
    List<ShiftCashOutItem>? cashOutEntries,
    String? status,
    DateTime? updatedAt,
    int? isSynced,
  }) {
    return ShiftRecordModel(
      id: id ?? this.id,
      cashierId: cashierId ?? this.cashierId,
      cashierName: cashierName ?? this.cashierName,
      openedAt: openedAt ?? this.openedAt,
      lastContinuedAt: lastContinuedAt ?? this.lastContinuedAt,
      closedAt: closedAt ?? this.closedAt,
      openingCash: openingCash ?? this.openingCash,
      countedPhysicalCash: countedPhysicalCash ?? this.countedPhysicalCash,
      cashOutEntries: cashOutEntries ?? this.cashOutEntries,
      status: status ?? this.status,
      updatedAt: updatedAt ?? this.updatedAt,
      isSynced: isSynced ?? this.isSynced,
    );
  }
}
