import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'auth_service.dart';
import 'supabase_service.dart';

/// Manages store-wide configuration (`store_settings`), including dynamic
/// tax (`isTaxEnabled`, `taxRate`, `taxLabel`) and single outlet info (`COFFI Bekasi`),
/// synchronized persistently across local `SharedPreferences` (`is_synced` 0/1)
/// and Supabase `public.store_settings`.
class StoreSettingsService extends ChangeNotifier {
  static final StoreSettingsService instance = StoreSettingsService._internal();
  StoreSettingsService._internal();

  static const String _prefsKey = 'cafeku_store_settings_v1';
  static const String _defaultOutlet = 'COFFI Bekasi';
  static const String _settingsRowId = 'default';

  bool _loaded = false;
  bool _isTaxEnabled = true;
  double _taxRate = 10.0;
  String _taxLabel = 'PB1 Tax';
  String _outletName = _defaultOutlet;
  int _isSynced = 1;
  DateTime? _updatedAt;
  bool _tableAvailable = true;

  bool get isTaxEnabled => _isTaxEnabled;
  double get taxRate => _taxRate;
  String get taxLabel => _taxLabel;
  String get outletName => _outletName;
  int get isSynced => _isSynced;
  bool get needsSync => _isSynced == 0;
  DateTime? get updatedAt => _updatedAt;

  String get formattedRate =>
      _taxRate % 1 == 0 ? _taxRate.toInt().toString() : _taxRate.toStringAsFixed(1);

  String get taxDisplayLabel =>
      _isTaxEnabled ? '$_taxLabel ($formattedRate%)' : '$_taxLabel (Nonaktif)';

  double calculateTax(double subtotal) {
    if (!_isTaxEnabled || _taxRate <= 0 || subtotal <= 0) return 0.0;
    return (subtotal * (_taxRate / 100.0)).roundToDouble();
  }

  bool get _isFlutterTest =>
      !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

  Future<void> load() async {
    bool changedFromPrefs = false;
    if (!_loaded) {
      _loaded = true;
      if (!_isFlutterTest) {
        try {
          final prefs = await SharedPreferences.getInstance();
          final raw = prefs.getString(_prefsKey);
          if (raw != null && raw.isNotEmpty) {
            final decoded = jsonDecode(raw) as Map<String, dynamic>;
            _applyMap(decoded, preserveSyncedFlag: true);
            changedFromPrefs = true;
          }
        } catch (e) {
          debugPrint('Notice: StoreSettingsService load prefs error: $e');
        }
      }
    }

    if (!_isFlutterTest &&
        _tableAvailable &&
        SupabaseService.instance.isConnected) {
      if (_isSynced == 0) {
        await syncIfPending();
      } else {
        await pullFromSupabase();
      }
    }
    if (changedFromPrefs) {
      notifyListeners();
    }
  }

  void _applyMap(
    Map<String, dynamic> map, {
    bool preserveSyncedFlag = false,
  }) {
    final enabledRaw = map['is_tax_enabled'];
    if (enabledRaw is bool) {
      _isTaxEnabled = enabledRaw;
    } else if (enabledRaw is num) {
      _isTaxEnabled = enabledRaw.toInt() != 0;
    }

    final rateRaw = map['tax_rate'];
    if (rateRaw is num) {
      _taxRate = rateRaw.toDouble().clamp(0.0, 100.0);
    }

    final labelRaw = map['tax_label']?.toString().trim();
    if (labelRaw != null && labelRaw.isNotEmpty) {
      _taxLabel = labelRaw;
    }

    final outletRaw = map['outlet_name']?.toString().trim();
    if (outletRaw != null && outletRaw.isNotEmpty) {
      _outletName = outletRaw;
    }

    final updatedRaw = map['updated_at']?.toString();
    if (updatedRaw != null && updatedRaw.trim().isNotEmpty) {
      var raw = updatedRaw.trim();
      final hasTz = RegExp(
        r'(Z|[+-]\d{2}(:?\d{2})?)$',
        caseSensitive: false,
      ).hasMatch(raw);
      if (!hasTz) raw = '${raw.replaceFirst(' ', 'T')}Z';
      _updatedAt = DateTime.tryParse(raw)?.toLocal();
    }

    if (preserveSyncedFlag) {
      final rawSync = map['is_synced'];
      if (rawSync is num) {
        _isSynced = rawSync.toInt() == 0 ? 0 : 1;
      } else if (rawSync is bool) {
        _isSynced = rawSync ? 1 : 0;
      }
    }
  }

  Future<void> _persistLocal() async {
    if (_isFlutterTest) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefsKey,
        jsonEncode({
          'id': _settingsRowId,
          'outlet_name': _outletName,
          'is_tax_enabled': _isTaxEnabled,
          'tax_rate': _taxRate,
          'tax_label': _taxLabel,
          'is_synced': _isSynced,
          'updated_at': (_updatedAt ?? DateTime.now()).toUtc().toIso8601String(),
        }),
      );
    } catch (_) {}
  }

  Future<void> pullFromSupabase() async {
    if (!_tableAvailable || !SupabaseService.instance.isConnected) return;
    if (_isSynced == 0) return; // Anti-overwrite: keep local unsynced changes
    try {
      final data = await SupabaseService.instance.client
          .from('store_settings')
          .select()
          .eq('id', _settingsRowId)
          .maybeSingle();
      if (data != null) {
        _applyMap(Map<String, dynamic>.from(data));
        _isSynced = 1;
        await _persistLocal();
        notifyListeners();
      }
    } catch (e) {
      final msg = e.toString().toLowerCase();
      if (msg.contains('does not exist') ||
          msg.contains('could not find the table') ||
          msg.contains('42p01') ||
          msg.contains('pgrst205')) {
        _tableAvailable = false;
      } else {
        debugPrint('Notice: pull store_settings error: $e');
      }
    }
  }

  void applyRemotePayload(Map<String, dynamic> record) {
    if (_isSynced == 0 || record.isEmpty) return;
    _applyMap(record);
    _isSynced = 1;
    unawaited(_persistLocal());
    notifyListeners();
  }

  Future<bool> saveTaxSettings({
    required bool isTaxEnabled,
    required double taxRate,
    required String taxLabel,
  }) async {
    final cleanLabel = taxLabel.trim().isEmpty ? 'PB1 Tax' : taxLabel.trim();
    _isTaxEnabled = isTaxEnabled;
    _taxRate = taxRate.clamp(0.0, 100.0);
    _taxLabel = cleanLabel;
    _updatedAt = DateTime.now();
    _isSynced = 0;
    notifyListeners();
    await _persistLocal();

    await syncIfPending();
    return true;
  }

  Future<bool> syncIfPending() async {
    if (_isSynced == 1 ||
        !_tableAvailable ||
        !SupabaseService.instance.isConnected) {
      return false;
    }
    try {
      final actorId = AuthService.instance.currentProfile?.id;
      final isUuid = actorId != null &&
          RegExp(
            r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
          ).hasMatch(actorId);

      await SupabaseService.instance.client.from('store_settings').upsert({
        'id': _settingsRowId,
        'outlet_name': _outletName,
        'is_tax_enabled': _isTaxEnabled,
        'tax_rate': _taxRate,
        'tax_label': _taxLabel,
        if (isUuid) 'updated_by': actorId,
        'updated_at': (_updatedAt ?? DateTime.now()).toUtc().toIso8601String(),
      });
      _isSynced = 1;
      await _persistLocal();
      notifyListeners();
      return true;
    } catch (e) {
      final msg = e.toString().toLowerCase();
      if (msg.contains('does not exist') ||
          msg.contains('could not find the table') ||
          msg.contains('42p01') ||
          msg.contains('pgrst205')) {
        _tableAvailable = false;
      } else {
        debugPrint('Notice: sync store_settings failed (queued is_synced=0): $e');
      }
      return false;
    }
  }

  @visibleForTesting
  void resetForTest() {
    _loaded = true;
    _isTaxEnabled = true;
    _taxRate = 10.0;
    _taxLabel = 'PB1 Tax';
    _outletName = _defaultOutlet;
    _isSynced = 1;
    _updatedAt = null;
    notifyListeners();
  }
}
