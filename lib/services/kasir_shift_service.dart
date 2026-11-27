import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../models/shift_model.dart';
import 'auth_service.dart';
import '../models/order_model.dart';
import 'supabase_service.dart';

class ShiftPettyCashEntry {
  final String id;
  final String note;
  final double amount;
  final String time;

  const ShiftPettyCashEntry({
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

  factory ShiftPettyCashEntry.fromJson(Map<String, dynamic> json) {
    return ShiftPettyCashEntry(
      id: json['id']?.toString() ?? '',
      note: json['note']?.toString() ?? 'Pengeluaran',
      amount: (json['amount'] as num?)?.toDouble() ?? 0.0,
      time: json['time']?.toString() ?? '00:00',
    );
  }
}

/// Manages active cashier shift lifecycle, cash drawer reconciliation,
/// petty cash, 24-hour shift rules, and Supabase `shifts` sync (`is_synced` 0/1).
class KasirShiftService extends ChangeNotifier {
  static final KasirShiftService instance = KasirShiftService._internal();
  KasirShiftService._internal();

  static const String _shiftPrefsKey = 'kasir_active_shift_v1';

  bool _loaded = false;
  String _shiftId = const Uuid().v4();
  DateTime _openedAt = DateTime.now();
  DateTime? _lastContinuedAt;
  DateTime? _closedAt;
  double _openingCash = 200000;
  double? _countedPhysicalCash;
  List<ShiftPettyCashEntry> _cashOutEntries = [];

  String get shiftId => _shiftId;
  DateTime get openedAt => _openedAt;
  DateTime? get lastContinuedAt => _lastContinuedAt;
  DateTime? get closedAt => _closedAt;
  double get openingCash => _openingCash;
  double? get countedPhysicalCash => _countedPhysicalCash;
  List<ShiftPettyCashEntry> get cashOutEntries =>
      List.unmodifiable(_cashOutEntries);

  double get totalCashOut =>
      _cashOutEntries.fold<double>(0.0, (sum, e) => sum + e.amount);

  bool get isClosed => _closedAt != null || _countedPhysicalCash != null;
  bool get isActive => !isClosed;

  DateTime get _reminderAnchor => _lastContinuedAt ?? _openedAt;

  /// True when shift is still active and has exceeded 24 hours since opened or last continued.
  bool get isOver24Hours =>
      isActive &&
      DateTime.now().difference(_reminderAnchor) >= const Duration(hours: 24);

  bool get wasContinued => _lastContinuedAt != null;

  Duration get elapsedSinceOpened => DateTime.now().difference(_openedAt);

  bool get _isFlutterTest =>
      !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    if (_isFlutterTest) return;

    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_shiftPrefsKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        _applyDecoded(decoded);
        notifyListeners();
        return;
      }

      // Migrate legacy daily key if it exists
      final now = DateTime.now();
      final legacyKey = 'kasir_shift_${now.year}_${now.month}_${now.day}';
      final legacyRaw = prefs.getString(legacyKey);
      if (legacyRaw != null && legacyRaw.isNotEmpty) {
        final decoded = jsonDecode(legacyRaw) as Map<String, dynamic>;
        _applyDecoded(decoded);
        await _persist();
        notifyListeners();
        return;
      }

      // First run: persist initial active shift start timestamp
      await _persist();
    } catch (_) {}
  }

  void _applyDecoded(Map<String, dynamic> decoded) {
    final rawId = decoded['id']?.toString().trim();
    _shiftId = (rawId != null && rawId.isNotEmpty) ? rawId : const Uuid().v4();

    final openedStr = decoded['opened_at']?.toString();
    _openedAt = openedStr != null
        ? OrderModel.parseTimestampToLocal(openedStr)
        : DateTime.now();

    final continuedStr = decoded['last_continued_at']?.toString();
    _lastContinuedAt = continuedStr != null
        ? OrderModel.parseTimestampToLocal(continuedStr)
        : null;

    final closedStr = decoded['closed_at']?.toString();
    _closedAt = closedStr != null
        ? OrderModel.parseTimestampToLocal(closedStr)
        : null;

    _openingCash = (decoded['opening_cash'] as num?)?.toDouble() ?? 200000;
    _countedPhysicalCash =
        (decoded['counted_physical_cash'] as num?)?.toDouble();

    final rawEntries = (decoded['cash_out'] as List?) ?? [];
    _cashOutEntries = rawEntries
        .whereType<Map<String, dynamic>>()
        .map(ShiftPettyCashEntry.fromJson)
        .toList();
  }

  ShiftRecordModel toShiftRecord() {
    final profile = AuthService.instance.currentProfile;
    return ShiftRecordModel(
      id: _shiftId,
      cashierId: profile?.id,
      cashierName: profile?.fullName.trim().isNotEmpty == true
          ? profile!.fullName.trim()
          : 'Kasir Outlet',
      openedAt: _openedAt,
      lastContinuedAt: _lastContinuedAt,
      closedAt: _closedAt,
      openingCash: _openingCash,
      countedPhysicalCash: _countedPhysicalCash,
      cashOutEntries: _cashOutEntries
          .map(
            (e) => ShiftCashOutItem(
              id: e.id,
              note: e.note,
              amount: e.amount,
              time: e.time,
            ),
          )
          .toList(),
      status: isClosed ? 'closed' : 'active',
      updatedAt: DateTime.now(),
      isSynced: 0,
    );
  }

  Future<void> _persist({bool syncRemote = true}) async {
    if (!_isFlutterTest) {
      try {
        final prefs = await SharedPreferences.getInstance();
        final payload = {
          'id': _shiftId,
          'opened_at': _openedAt.toUtc().toIso8601String(),
          'last_continued_at': _lastContinuedAt?.toUtc().toIso8601String(),
          'closed_at': _closedAt?.toUtc().toIso8601String(),
          'opening_cash': _openingCash,
          'counted_physical_cash': _countedPhysicalCash,
          'cash_out': _cashOutEntries.map((e) => e.toJson()).toList(),
        };
        await prefs.setString(_shiftPrefsKey, jsonEncode(payload));
      } catch (_) {}
    }
    if (syncRemote) {
      unawaited(SupabaseService.instance.saveShiftRecord(toShiftRecord()));
    }
  }

  Future<void> updateOpeningCash(double amount) async {
    _openingCash = amount;
    notifyListeners();
    await _persist();
  }

  Future<void> addCashOut(ShiftPettyCashEntry entry) async {
    _cashOutEntries.insert(0, entry);
    notifyListeners();
    await _persist();
  }

  Future<void> removeCashOut(String id) async {
    _cashOutEntries.removeWhere((e) => e.id == id);
    notifyListeners();
    await _persist();
  }

  /// Marks the active shift as continued when exceeding 24 hours without closing.
  Future<void> continueShift() async {
    if (isClosed) return;
    _lastContinuedAt = DateTime.now();
    notifyListeners();
    await _persist();
  }

  /// Closes the current shift with physical cash reconciliation.
  Future<void> closeShift(double physicalCash) async {
    _countedPhysicalCash = physicalCash;
    _closedAt = DateTime.now();
    notifyListeners();
    await _persist();
  }

  /// Opens a brand-new active shift with fresh opening cash and cleared petty cash.
  Future<void> openNewShift(double newOpeningCash) async {
    _shiftId = const Uuid().v4();
    _openedAt = DateTime.now();
    _lastContinuedAt = null;
    _closedAt = null;
    _countedPhysicalCash = null;
    _openingCash = newOpeningCash;
    _cashOutEntries = [];
    notifyListeners();
    await _persist();
  }

  @visibleForTesting
  void setShiftOpenedAtForTest(DateTime openedAt) {
    _loaded = true;
    _shiftId = const Uuid().v4();
    _openedAt = openedAt;
    _lastContinuedAt = null;
    _closedAt = null;
    _countedPhysicalCash = null;
    notifyListeners();
  }

  @visibleForTesting
  void resetForTest() {
    _loaded = true;
    _shiftId = const Uuid().v4();
    _openedAt = DateTime.now();
    _lastContinuedAt = null;
    _closedAt = null;
    _openingCash = 200000;
    _countedPhysicalCash = null;
    _cashOutEntries = [];
    notifyListeners();
  }
}
