import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/constants/app_colors.dart';
import '../../core/utils/currency_formatter.dart';
import '../../models/order_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/order_provider.dart';
import 'widgets/receipt_dialog.dart';

enum _KasirReportTab { ringkasan, riwayat }

class _PettyCashEntry {
  final String id;
  final String note;
  final double amount;
  final String time;

  const _PettyCashEntry({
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

  factory _PettyCashEntry.fromJson(Map<String, dynamic> json) {
    return _PettyCashEntry(
      id: json['id']?.toString() ?? '',
      note: json['note']?.toString() ?? 'Pengeluaran',
      amount: (json['amount'] as num?)?.toDouble() ?? 0.0,
      time: json['time']?.toString() ?? '00:00',
    );
  }
}

class KasirReportScreen extends StatefulWidget {
  final int initialTabIndex; // 0 = Ringkasan Shift, 1 = Riwayat Hari Ini
  final bool openCloseShiftOnStart;

  const KasirReportScreen({
    super.key,
    this.initialTabIndex = 0,
    this.openCloseShiftOnStart = false,
  });

  @override
  State<KasirReportScreen> createState() => _KasirReportScreenState();
}

class _KasirReportScreenState extends State<KasirReportScreen> {
  _KasirReportTab? _activeTabField;
  final TextEditingController _searchController = TextEditingController();
  String? _filterKey; // null = Semua, 'cash', 'qris', 'transfer', 'selesai', 'dibatalkan'

  // Shift Cash Drawer State (persisted per calendar day)
  double _openingCash = 200000;
  double? _countedPhysicalCash;
  List<_PettyCashEntry> _cashOutEntries = [];

  _KasirReportTab get _activeTab =>
      _activeTabField ??
      (widget.initialTabIndex == 1
          ? _KasirReportTab.riwayat
          : _KasirReportTab.ringkasan);
  set _activeTab(_KasirReportTab val) => _activeTabField = val;

  String get _todayPrefsKey {
    final now = DateTime.now();
    return 'kasir_shift_${now.year}_${now.month}_${now.day}';
  }

  @override
  void initState() {
    super.initState();
    _activeTabField = widget.initialTabIndex == 1
        ? _KasirReportTab.riwayat
        : _KasirReportTab.ringkasan;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _loadShiftState();
      if (!mounted) return;
      final orderProvider = context.read<OrderProvider>();
      await orderProvider.refreshOrders();
      if (!mounted) return;
      if (widget.openCloseShiftOnStart) {
        final cashSales = orderProvider.orders
            .where((o) =>
                _isToday(o.createdAt) &&
                !o.isCancelled &&
                !o.isWaitingValidation &&
                o.isCashPayment)
            .fold<double>(0.0, (sum, o) => sum + o.totalAmount);
        final totalCashOut = _cashOutEntries.fold<double>(
          0.0,
          (sum, e) => sum + e.amount,
        );
        _showCloseShiftSheet(_openingCash + cashSales - totalCashOut);
      }
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadShiftState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_todayPrefsKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        if (!mounted) return;
        setState(() {
          _openingCash = (decoded['opening_cash'] as num?)?.toDouble() ?? 200000;
          _countedPhysicalCash =
              (decoded['counted_physical_cash'] as num?)?.toDouble();
          final rawEntries = (decoded['cash_out'] as List?) ?? [];
          _cashOutEntries = rawEntries
              .whereType<Map<String, dynamic>>()
              .map(_PettyCashEntry.fromJson)
              .toList();
        });
      }
    } catch (_) {}
  }

  Future<void> _saveShiftState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final payload = {
        'opening_cash': _openingCash,
        'counted_physical_cash': _countedPhysicalCash,
        'cash_out': _cashOutEntries.map((e) => e.toJson()).toList(),
      };
      await prefs.setString(_todayPrefsKey, jsonEncode(payload));
    } catch (_) {}
  }

  bool _isToday(DateTime dt) {
    final now = DateTime.now();
    return dt.year == now.year && dt.month == now.month && dt.day == now.day;
  }

  // =========================================================================
  // MODALS: MODAL AWAL, KAS KELUAR (PETTY CASH), REKONSILIASI / TUTUP SHIFT
  // =========================================================================

  void _showOpeningCashSheet() {
    final ctrl = TextEditingController(
      text: CurrencyFormatter.formatNumber(_openingCash),
    );
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: EdgeInsets.fromLTRB(
          20,
          12,
          20,
          MediaQuery.of(ctx).viewInsets.bottom + 24,
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _sheetHandle(),
              const SizedBox(height: 16),
              Text(
                'Atur Modal Awal Kasir',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 16.5,
                  fontWeight: FontWeight.w800,
                  color: const Color(0xFF4A2E21),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Uang pecahan awal di laci kasir sebelum menerima transaksi.',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12,
                  color: const Color(0xFF9C7F6C),
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: ctrl,
                keyboardType: TextInputType.number,
                inputFormatters: [ThousandsSeparatorInputFormatter()],
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: const Color(0xFF4A2E21),
                ),
                decoration: _inputDeco(prefix: 'Rp ', hint: '200.000'),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF4A2E21),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: () {
                    setState(() {
                      _openingCash = CurrencyFormatter.parse(ctrl.text);
                    });
                    _saveShiftState();
                    Navigator.pop(ctx);
                  },
                  child: Text(
                    'Simpan Modal Awal',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showAddCashOutSheet() {
    final noteCtrl = TextEditingController();
    final amountCtrl = TextEditingController();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: EdgeInsets.fromLTRB(
          20,
          12,
          20,
          MediaQuery.of(ctx).viewInsets.bottom + 24,
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _sheetHandle(),
              const SizedBox(height: 16),
              Text(
                'Catat Kas Keluar (Petty Cash)',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 16.5,
                  fontWeight: FontWeight.w800,
                  color: const Color(0xFF4A2E21),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Catat pengeluaran kecil dari laci kasir (es batu, galon, susu, dll.).',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12,
                  color: const Color(0xFF9C7F6C),
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: noteCtrl,
                decoration: _inputDeco(hint: 'Keterangan (misal: Beli Es Batu)'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: amountCtrl,
                keyboardType: TextInputType.number,
                inputFormatters: [ThousandsSeparatorInputFormatter()],
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: const Color(0xFF4A2E21),
                ),
                decoration: _inputDeco(prefix: 'Rp ', hint: '25.000'),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF4A2E21),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: () {
                    final amt = CurrencyFormatter.parse(amountCtrl.text);
                    final note = noteCtrl.text.trim();
                    if (amt <= 0) return;
                    setState(() {
                      _cashOutEntries.insert(
                        0,
                        _PettyCashEntry(
                          id: DateTime.now().millisecondsSinceEpoch.toString(),
                          note: note.isEmpty ? 'Pengeluaran Operasional' : note,
                          amount: amt,
                          time: DateFormat('HH:mm').format(DateTime.now()),
                        ),
                      );
                    });
                    _saveShiftState();
                    Navigator.pop(ctx);
                  },
                  child: Text(
                    'Simpan Kas Keluar',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showCloseShiftSheet(double expectedCash) {
    final ctrl = TextEditingController(
      text: CurrencyFormatter.formatNumber(_countedPhysicalCash ?? expectedCash),
    );

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final physical = CurrencyFormatter.parse(ctrl.text);
          final diff = physical - expectedCash;
          final isBalanced = diff.abs() < 1;

          return Container(
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            ),
            padding: EdgeInsets.fromLTRB(
              20,
              12,
              20,
              MediaQuery.of(ctx).viewInsets.bottom + 24,
            ),
            child: SafeArea(
              top: false,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _sheetHandle(),
                    const SizedBox(height: 16),
                    Text(
                      'Hitung Kas & Rekap Tutup Shift',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w800,
                        color: const Color(0xFF4A2E21),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFAF6F0),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: const Color(0xFFEFE5DB)),
                      ),
                      child: Column(
                        children: [
                          _kvRow(
                            'Ekspektasi Uang di Laci',
                            CurrencyFormatter.format(expectedCash),
                            isBold: true,
                          ),
                          const SizedBox(height: 8),
                          _kvRow(
                            'Selisih (Fisik - Sistem)',
                            isBalanced
                                ? 'Rp 0 (BALANCE)'
                                : '${diff > 0 ? '+' : ''}${CurrencyFormatter.format(diff)}',
                            isBold: true,
                            valueColor: isBalanced
                                ? const Color(0xFF16A34A)
                                : (diff < 0
                                    ? const Color(0xFFDC2626)
                                    : const Color(0xFF2563EB)),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Total Uang Tunai Fisik di Laci (Rp)',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF4A2E21),
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: ctrl,
                      keyboardType: TextInputType.number,
                      inputFormatters: [ThousandsSeparatorInputFormatter()],
                      onChanged: (_) => setModalState(() {}),
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: const Color(0xFF4A2E21),
                      ),
                      decoration: _inputDeco(prefix: 'Rp ', hint: '0'),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF4A2E21),
                          foregroundColor: Colors.white,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: () {
                          setState(() {
                            _countedPhysicalCash =
                                CurrencyFormatter.parse(ctrl.text);
                          });
                          _saveShiftState();
                          Navigator.pop(ctx);
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                isBalanced
                                    ? 'Rekap shift disimpan — Kas laci BALANCE!'
                                    : 'Rekap shift disimpan dengan selisih ${CurrencyFormatter.format(diff)}.',
                              ),
                              backgroundColor: isBalanced
                                  ? const Color(0xFF16A34A)
                                  : const Color(0xFF4A2E21),
                            ),
                          );
                        },
                        child: Text(
                          'Simpan Rekap Kas Shift',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  void _showTransactionDetailSheet(OrderModel order) {
    final dateFmt = DateFormat('dd MMM yyyy, HH:mm');
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _sheetHandle(),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            order.invoiceNumber.startsWith('#')
                                ? order.invoiceNumber
                                : '#${order.invoiceNumber}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 16.5,
                              fontWeight: FontWeight.w800,
                              color: const Color(0xFF2B1B12),
                            ),
                          ),
                          Text(
                            '${dateFmt.format(order.createdAt)} • ${order.paymentMethodLabel}',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12,
                              color: const Color(0xFF9C7F6C),
                            ),
                          ),
                        ],
                      ),
                    ),
                    _statusBadge(order),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFAF6F0),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFEFE5DB)),
                  ),
                  child: Column(
                    children: [
                      _kvRow(
                        'Pelanggan',
                        order.customerName?.isNotEmpty == true
                            ? order.customerName!
                            : 'Pelanggan',
                      ),
                      const SizedBox(height: 5),
                      _kvRow(
                        'Tipe Layanan',
                        order.isDineIn
                            ? 'Dine-In (${order.tableNumber ?? "Meja"})'
                            : (order.isDelivery ? 'Delivery' : 'Takeaway'),
                      ),
                      const SizedBox(height: 5),
                      _kvRow('Kasir', order.cashierName ?? 'Kasir COFFI'),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'RINCIAN ITEM (${order.items.length})',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.7,
                    color: const Color(0xFF9C7F6C),
                  ),
                ),
                const SizedBox(height: 8),
                ...order.items.map(
                  (item) => Padding(
                    padding: const EdgeInsets.only(bottom: 7),
                    child: Row(
                      children: [
                        Text(
                          '${item.quantity}x',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: const Color(0xFF4A2E21),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            item.productName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF2B1B12),
                            ),
                          ),
                        ),
                        Text(
                          CurrencyFormatter.format(item.subtotal),
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF4A2E21),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const Divider(height: 20, color: Color(0xFFEFE5DB)),
                _kvRow('Subtotal', CurrencyFormatter.format(order.subtotalAmount)),
                const SizedBox(height: 4),
                _kvRow('PB1 (10%)', CurrencyFormatter.format(order.taxAmount)),
                const SizedBox(height: 6),
                _kvRow(
                  'Total Bayar',
                  CurrencyFormatter.format(order.totalAmount),
                  isBold: true,
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final buf = StringBuffer()
                            ..writeln('COFFI POS - STRUK')
                            ..writeln('No: ${order.invoiceNumber}')
                            ..writeln('Waktu: ${dateFmt.format(order.createdAt)}')
                            ..writeln('Metode: ${order.paymentMethodLabel}');
                          for (final i in order.items) {
                            buf.writeln(
                              '${i.quantity}x ${i.productName} = ${CurrencyFormatter.format(i.subtotal)}',
                            );
                          }
                          buf.writeln(
                            'TOTAL: ${CurrencyFormatter.format(order.totalAmount)}',
                          );
                          await Clipboard.setData(
                            ClipboardData(text: buf.toString()),
                          );
                          if (ctx.mounted) Navigator.pop(ctx);
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Struk disalin ke clipboard.'),
                                backgroundColor: Color(0xFF4A2E21),
                              ),
                            );
                          }
                        },
                        icon: const Icon(Icons.copy_rounded, size: 16),
                        label: const FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text('Salin Struk'),
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF4A2E21),
                          side: const BorderSide(color: Color(0xFFE5D7C9)),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 12,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          showDialog(
                            context: context,
                            builder: (_) => ReceiptDialog(
                              order: order,
                              paymentMethod: order.paymentMethodLabel,
                              amountPaid: order.totalAmount,
                              changeAmount: 0,
                              onNewTransaction: () {},
                            ),
                          );
                        },
                        icon: const Icon(Icons.print_rounded, size: 16),
                        label: const FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text('Lihat Struk'),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF4A2E21),
                          foregroundColor: Colors.white,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 12,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // =========================================================================
  // MAIN BUILD
  // =========================================================================

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final orderProvider = context.watch<OrderProvider>();

    final cashierName = (auth.currentProfile?.fullName ?? 'Kasir COFFI')
        .replaceAll(RegExp(r'\s*\(.*?\)'), '')
        .trim();

    final todayAllOrders = orderProvider.orders
        .where((o) => _isToday(o.createdAt))
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    final todayValidOrders = todayAllOrders
        .where((o) => !o.isCancelled && !o.isWaitingValidation)
        .toList();
    final todayCancelledOrders =
        todayAllOrders.where((o) => o.isCancelled).toList();
    final todayCompletedOrders =
        todayAllOrders.where((o) => o.isCompleted).toList();
    final todayActiveOrders = todayAllOrders
        .where((o) => !o.isCancelled && !o.isCompleted)
        .toList();

    final totalSales = todayValidOrders.fold<double>(
      0.0,
      (sum, o) => sum + o.totalAmount,
    );
    final totalSubtotal = todayValidOrders.fold<double>(
      0.0,
      (sum, o) => sum + o.subtotalAmount,
    );
    final totalTax = todayValidOrders.fold<double>(
      0.0,
      (sum, o) => sum + o.taxAmount,
    );
    final totalItemsSold = todayValidOrders.fold<int>(
      0,
      (sum, o) => sum + o.items.fold(0, (s, i) => s + i.quantity),
    );
    final avgOrderValue =
        todayValidOrders.isEmpty ? 0.0 : totalSales / todayValidOrders.length;
    final cancelledTotal = todayCancelledOrders.fold<double>(
      0.0,
      (sum, o) => sum + o.totalAmount,
    );

    // Payment method breakdown
    final cashOrders = todayValidOrders.where((o) => o.isCashPayment).toList();
    final qrisOrders = todayValidOrders
        .where((o) =>
            o.resolvedPaymentMethod == 'qris' ||
            o.resolvedPaymentMethod == 'cashless')
        .toList();
    final transferOrders = todayValidOrders
        .where((o) => o.resolvedPaymentMethod == 'transfer')
        .toList();

    final cashTotal = cashOrders.fold<double>(0.0, (s, o) => s + o.totalAmount);
    final qrisTotal = qrisOrders.fold<double>(0.0, (s, o) => s + o.totalAmount);
    final transferTotal =
        transferOrders.fold<double>(0.0, (s, o) => s + o.totalAmount);

    // Cash drawer calculation
    final totalCashOut = _cashOutEntries.fold<double>(
      0.0,
      (sum, e) => sum + e.amount,
    );
    final expectedCash = _openingCash + cashTotal - totalCashOut;

    // Order type breakdown
    final dineInOrders = todayValidOrders.where((o) => o.isDineIn).toList();
    final takeawayOrders = todayValidOrders.where((o) => o.isTakeaway).toList();
    final deliveryOrders = todayValidOrders.where((o) => o.isDelivery).toList();

    // Top products today
    final Map<String, ({int qty, double rev})> itemSalesMap = {};
    for (final o in todayValidOrders) {
      for (final item in o.items) {
        final prev = itemSalesMap[item.productName];
        itemSalesMap[item.productName] = (
          qty: (prev?.qty ?? 0) + item.quantity,
          rev: (prev?.rev ?? 0.0) + item.subtotal,
        );
      }
    }
    final topProducts = itemSalesMap.entries.toList()
      ..sort((a, b) => b.value.qty.compareTo(a.value.qty));

    // Filtered transactions for Riwayat Hari Ini tab
    final query = _searchController.text.trim().toLowerCase();
    final filteredTodayOrders = todayAllOrders.where((o) {
      if (_filterKey == 'cash' && !o.isCashPayment) return false;
      if (_filterKey == 'qris' &&
          o.resolvedPaymentMethod != 'qris' &&
          o.resolvedPaymentMethod != 'cashless') {
        return false;
      }
      if (_filterKey == 'transfer' && o.resolvedPaymentMethod != 'transfer') {
        return false;
      }
      if (_filterKey == 'selesai' && !o.isCompleted) return false;
      if (_filterKey == 'dibatalkan' && !o.isCancelled) return false;
      if (query.isNotEmpty) {
        return o.invoiceNumber.toLowerCase().contains(query) ||
            (o.customerName?.toLowerCase().contains(query) ?? false) ||
            o.paymentMethodLabel.toLowerCase().contains(query) ||
            o.items.any((i) => i.productName.toLowerCase().contains(query));
      }
      return true;
    }).toList();

    final dateLabel = DateFormat('EEE, dd MMM yyyy').format(DateTime.now());

    return Scaffold(
      backgroundColor: const Color(0xFFFAF6F0),
      body: Column(
        children: [
          // Top White Header
          Container(
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(
                bottom: BorderSide(color: Color(0xFFEFE6DC), width: 1),
              ),
            ),
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 14, 14),
                child: Column(
                  children: [
                    Row(
                      children: [
                        IconButton(
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(
                            Icons.arrow_back_rounded,
                            color: Color(0xFF4A2E21),
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Laporan Kasir',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 18.5,
                                  fontWeight: FontWeight.w800,
                                  color: const Color(0xFF4A2E21),
                                ),
                              ),
                              Text(
                                '$dateLabel • Kasir: ${cashierName.isEmpty ? "Kasir" : cashierName}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFF9C7F6C),
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Muat ulang laporan',
                          onPressed: () => orderProvider.refreshOrders(),
                          icon: const Icon(
                            Icons.refresh_rounded,
                            color: Color(0xFF4A2E21),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    // 2-Tab Segmented Switcher
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEDE4DA),
                          borderRadius: BorderRadius.circular(24),
                        ),
                        child: Row(
                          children: [
                            _buildTabPill(
                              label: 'Ringkasan Shift',
                              tab: _KasirReportTab.ringkasan,
                            ),
                            _buildTabPill(
                              label: 'Riwayat Hari Ini (${todayAllOrders.length})',
                              tab: _KasirReportTab.riwayat,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Active Tab Body
          Expanded(
            child: RefreshIndicator(
              color: const Color(0xFF4A2E21),
              onRefresh: () => orderProvider.refreshOrders(),
              child: _activeTab == _KasirReportTab.ringkasan
                  ? _buildSummaryBody(
                      totalSales: totalSales,
                      totalSubtotal: totalSubtotal,
                      totalTax: totalTax,
                      totalItemsSold: totalItemsSold,
                      avgOrderValue: avgOrderValue,
                      validCount: todayValidOrders.length,
                      completedCount: todayCompletedOrders.length,
                      activeCount: todayActiveOrders.length,
                      cancelledCount: todayCancelledOrders.length,
                      cancelledTotal: cancelledTotal,
                      cashTotal: cashTotal,
                      cashCount: cashOrders.length,
                      qrisTotal: qrisTotal,
                      qrisCount: qrisOrders.length,
                      transferTotal: transferTotal,
                      transferCount: transferOrders.length,
                      totalCashOut: totalCashOut,
                      expectedCash: expectedCash,
                      dineInCount: dineInOrders.length,
                      dineInTotal: dineInOrders.fold(0.0, (s, o) => s + o.totalAmount),
                      takeawayCount: takeawayOrders.length,
                      takeawayTotal: takeawayOrders.fold(0.0, (s, o) => s + o.totalAmount),
                      deliveryCount: deliveryOrders.length,
                      deliveryTotal: deliveryOrders.fold(0.0, (s, o) => s + o.totalAmount),
                      topProducts: topProducts.take(5).toList(),
                      recentOrders: todayAllOrders.take(3).toList(),
                      totalTodayOrdersCount: todayAllOrders.length,
                    )
                  : _buildTodayHistoryBody(filteredTodayOrders),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTabPill({
    required String label,
    required _KasirReportTab tab,
  }) {
    final isSelected = _activeTab == tab;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _activeTab = tab),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 8),
          decoration: BoxDecoration(
            color: isSelected ? const Color(0xFF4A2E21) : Colors.transparent,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12,
              fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
              color: isSelected ? Colors.white : const Color(0xFF5D4638),
            ),
          ),
        ),
      ),
    );
  }

  // =========================================================================
  // TAB 1: RINGKASAN SHIFT & PENJUALAN HARI INI
  // =========================================================================

  Widget _buildSummaryBody({
    required double totalSales,
    required double totalSubtotal,
    required double totalTax,
    required int totalItemsSold,
    required double avgOrderValue,
    required int validCount,
    required int completedCount,
    required int activeCount,
    required int cancelledCount,
    required double cancelledTotal,
    required double cashTotal,
    required int cashCount,
    required double qrisTotal,
    required int qrisCount,
    required double transferTotal,
    required int transferCount,
    required double totalCashOut,
    required double expectedCash,
    required int dineInCount,
    required double dineInTotal,
    required int takeawayCount,
    required double takeawayTotal,
    required int deliveryCount,
    required double deliveryTotal,
    required List<MapEntry<String, ({int qty, double rev})>> topProducts,
    required List<OrderModel> recentOrders,
    required int totalTodayOrdersCount,
  }) {
    final denom = totalSales > 0 ? totalSales : 1.0;

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 30),
      children: [
        // 1. HERO TOTAL PENJUALAN HARI INI
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [
                Color(0xFF5A3726),
                Color(0xFF42271B),
                Color(0xFF2F1B12),
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(24),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF4A2E21).withOpacity(0.24),
                blurRadius: 18,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.point_of_sale_rounded,
                    size: 16,
                    color: Color(0xFFFBE7CE),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      'TOTAL PENJUALAN HARI INI',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.9,
                        color: const Color(0xFFF3DFCE),
                      ),
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.14),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      '$validCount Order Valid',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFFFDE68A),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  CurrencyFormatter.format(totalSales),
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 30,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.6,
                    color: Colors.white,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    _heroSubStat('Subtotal', CurrencyFormatter.formatCompact(totalSubtotal)),
                    _heroSubStat('PB1 10%', CurrencyFormatter.formatCompact(totalTax)),
                    _heroSubStat('Item Terjual', '$totalItemsSold'),
                    _heroSubStat('Rata-rata', CurrencyFormatter.formatCompact(avgOrderValue)),
                  ],
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 16),

        // 2. METODE PEMBAYARAN (CASH / QRIS / TRANSFER)
        _sectionCard(
          title: 'Rincian Metode Pembayaran',
          child: Column(
            children: [
              _paymentBarRow(
                icon: Icons.payments_rounded,
                iconBg: const Color(0xFFEFF6FF),
                iconColor: const Color(0xFF2563EB),
                label: 'Tunai (Cash)',
                count: cashCount,
                amount: cashTotal,
                ratio: (cashTotal / denom).clamp(0.0, 1.0),
              ),
              const SizedBox(height: 12),
              _paymentBarRow(
                icon: Icons.qr_code_2_rounded,
                iconBg: const Color(0xFFF5F3FF),
                iconColor: const Color(0xFF7C3AED),
                label: 'QRIS / Cashless',
                count: qrisCount,
                amount: qrisTotal,
                ratio: (qrisTotal / denom).clamp(0.0, 1.0),
              ),
              const SizedBox(height: 12),
              _paymentBarRow(
                icon: Icons.account_balance_rounded,
                iconBg: const Color(0xFFECFDF5),
                iconColor: const Color(0xFF0D9488),
                label: 'Transfer Bank',
                count: transferCount,
                amount: transferTotal,
                ratio: (transferTotal / denom).clamp(0.0, 1.0),
              ),
            ],
          ),
        ),

        const SizedBox(height: 14),

        // 3. REKAP LACI KAS (CASH DRAWER & PETTY CASH - STANDAR POS CAFE)
        _sectionCard(
          title: 'Rekap Laci Kas (Shift Kasir)',
          trailing: TextButton(
            onPressed: _showOpeningCashSheet,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(
              'Ubah Modal',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF4A2E21),
              ),
            ),
          ),
          child: Column(
            children: [
              _kvRow('Modal Awal Kasir', CurrencyFormatter.format(_openingCash)),
              const SizedBox(height: 6),
              _kvRow(
                'Penjualan Tunai Masuk',
                '+ ${CurrencyFormatter.format(cashTotal)}',
                valueColor: const Color(0xFF16A34A),
              ),
              const SizedBox(height: 6),
              _kvRow(
                'Kas Keluar / Petty Cash (${_cashOutEntries.length})',
                '- ${CurrencyFormatter.format(totalCashOut)}',
                valueColor: totalCashOut > 0
                    ? const Color(0xFFDC2626)
                    : const Color(0xFF8C7262),
              ),
              if (_cashOutEntries.isNotEmpty) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFAF6F0),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    children: _cashOutEntries.map((entry) {
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${entry.time} • ${entry.note}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 11.5,
                                  color: const Color(0xFF5D4638),
                                ),
                              ),
                            ),
                            Text(
                              '-${CurrencyFormatter.format(entry.amount)}',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFFDC2626),
                              ),
                            ),
                            const SizedBox(width: 4),
                            GestureDetector(
                              onTap: () {
                                setState(() {
                                  _cashOutEntries
                                      .removeWhere((e) => e.id == entry.id);
                                });
                                _saveShiftState();
                              },
                              child: const Icon(
                                Icons.close_rounded,
                                size: 15,
                                color: Color(0xFF9C7F6C),
                              ),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 10),
                child: Divider(height: 1, color: Color(0xFFF3EBE3)),
              ),
              _kvRow(
                'Ekspektasi Uang di Laci',
                CurrencyFormatter.format(expectedCash),
                isBold: true,
              ),
              if (_countedPhysicalCash != null) ...[
                const SizedBox(height: 6),
                _kvRow(
                  'Uang Fisik Terhitung',
                  CurrencyFormatter.format(_countedPhysicalCash!),
                  isBold: true,
                ),
                const SizedBox(height: 6),
                Builder(
                  builder: (_) {
                    final diff = _countedPhysicalCash! - expectedCash;
                    final bal = diff.abs() < 1;
                    return _kvRow(
                      'Status Rekonsiliasi',
                      bal
                          ? 'BALANCE (Rp 0)'
                          : '${diff > 0 ? '+' : ''}${CurrencyFormatter.format(diff)}',
                      isBold: true,
                      valueColor: bal
                          ? const Color(0xFF16A34A)
                          : (diff < 0
                              ? const Color(0xFFDC2626)
                              : const Color(0xFF2563EB)),
                    );
                  },
                ),
              ],
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _showAddCashOutSheet,
                      icon: const Icon(Icons.remove_circle_outline, size: 16),
                      label: const FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text('Kas Keluar'),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF4A2E21),
                        side: const BorderSide(color: Color(0xFFE5D7C9)),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 11,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(13),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () => _showCloseShiftSheet(expectedCash),
                      icon: const Icon(Icons.fact_check_rounded, size: 16),
                      label: const FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text('Hitung Shift'),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF4A2E21),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 11,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(13),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),

        const SizedBox(height: 14),

        // 4. TIPE LAYANAN & STATUS PESANAN (VOID / BATAL)
        _sectionCard(
          title: 'Tipe Layanan & Audit Status',
          child: Column(
            children: [
              Row(
                children: [
                  _channelBox('Dine-In', dineInCount, dineInTotal, const Color(0xFFB45309)),
                  const SizedBox(width: 8),
                  _channelBox('Takeaway', takeawayCount, takeawayTotal, const Color(0xFF7C3AED)),
                  const SizedBox(width: 8),
                  _channelBox('Delivery', deliveryCount, deliveryTotal, const Color(0xFF0369A1)),
                ],
              ),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Divider(height: 1, color: Color(0xFFF3EBE3)),
              ),
              _kvRow('Pesanan Selesai', '$completedCount transaksi', valueColor: const Color(0xFF16A34A)),
              const SizedBox(height: 5),
              _kvRow('Pesanan Masih Berjalan', '$activeCount transaksi', valueColor: const Color(0xFFD97706)),
              const SizedBox(height: 5),
              _kvRow(
                'Void / Dibatalkan ($cancelledCount)',
                CurrencyFormatter.format(cancelledTotal),
                valueColor: cancelledCount > 0 ? const Color(0xFFDC2626) : const Color(0xFF8C7262),
              ),
            ],
          ),
        ),

        const SizedBox(height: 14),

        // 5. TOP 5 MENU TERLARIS HARI INI
        _sectionCard(
          title: 'Menu Terlaris Hari Ini',
          child: topProducts.isEmpty
              ? Text(
                  'Belum ada produk terjual hari ini.',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12.5,
                    color: const Color(0xFF9C7F6C),
                  ),
                )
              : Column(
                  children: topProducts.asMap().entries.map((entry) {
                    final rank = entry.key + 1;
                    final e = entry.value;
                    return Padding(
                      padding: EdgeInsets.only(
                        bottom: rank < topProducts.length ? 10 : 0,
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 24,
                            height: 24,
                            decoration: BoxDecoration(
                              color: rank == 1
                                  ? const Color(0xFF4A2E21)
                                  : const Color(0xFFFAF6F0),
                              shape: BoxShape.circle,
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              '$rank',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: rank == 1
                                    ? Colors.white
                                    : const Color(0xFF4A2E21),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  e.key,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: const Color(0xFF2B1B12),
                                  ),
                                ),
                                Text(
                                  '${e.value.qty} terjual',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 11,
                                    color: const Color(0xFF9C7F6C),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            CurrencyFormatter.format(e.value.rev),
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: const Color(0xFF4A2E21),
                            ),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                ),
        ),

        const SizedBox(height: 14),

        // 6. RINGKASAN RIWAYAT TRANSAKSI HARI INI + CTA KE TAB RIWAYAT
        _sectionCard(
          title: 'Riwayat Transaksi Hari Ini',
          trailing: TextButton(
            onPressed: () =>
                setState(() => _activeTab = _KasirReportTab.riwayat),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(
              'Semua ($totalTodayOrdersCount) →',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: const Color(0xFF4A2E21),
              ),
            ),
          ),
          child: recentOrders.isEmpty
              ? Text(
                  'Belum ada riwayat transaksi hari ini.',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12.5,
                    color: const Color(0xFF9C7F6C),
                  ),
                )
              : Column(
                  children: recentOrders
                      .map((order) => _buildTransactionCard(order, compact: true))
                      .toList(),
                ),
        ),
      ],
    );
  }

  // =========================================================================
  // TAB 2: RIWAYAT TRANSAKSI HARI INI (FULL SEARCHABLE LIST)
  // =========================================================================

  Widget _buildTodayHistoryBody(List<OrderModel> orders) {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      children: [
        // Search Input
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFEFE5DB)),
          ),
          child: TextField(
            controller: _searchController,
            onChanged: (_) => setState(() {}),
            style: GoogleFonts.plusJakartaSans(
              fontSize: 13.5,
              color: const Color(0xFF4A2E21),
            ),
            decoration: InputDecoration(
              prefixIcon: const Icon(
                Icons.search_rounded,
                size: 19,
                color: Color(0xFFA88D7B),
              ),
              suffixIcon: _searchController.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: Color(0xFFA88D7B),
                      ),
                      onPressed: () {
                        _searchController.clear();
                        setState(() {});
                      },
                    )
                  : null,
              hintText: 'Cari #invoice, pelanggan, atau menu...',
              hintStyle: GoogleFonts.plusJakartaSans(
                fontSize: 13,
                color: const Color(0xFFBBA89A),
              ),
              border: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 12,
              ),
            ),
          ),
        ),

        const SizedBox(height: 10),

        // Filter Chips
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _filterChip('Semua', null),
              const SizedBox(width: 6),
              _filterChip('Cash', 'cash'),
              const SizedBox(width: 6),
              _filterChip('QRIS', 'qris'),
              const SizedBox(width: 6),
              _filterChip('Transfer', 'transfer'),
              const SizedBox(width: 6),
              _filterChip('Selesai', 'selesai'),
              const SizedBox(width: 6),
              _filterChip('Batal', 'dibatalkan'),
            ],
          ),
        ),

        const SizedBox(height: 14),

        if (orders.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 42, horizontal: 20),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0xFFF1E8DF)),
            ),
            child: Column(
              children: [
                const Icon(
                  Icons.receipt_long_outlined,
                  size: 36,
                  color: Color(0xFFB8A394),
                ),
                const SizedBox(height: 10),
                Text(
                  'Tidak ada transaksi hari ini yang cocok',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: const Color(0xFF4A2E21),
                  ),
                ),
              ],
            ),
          )
        else
          ...orders.map((order) => _buildTransactionCard(order)),
      ],
    );
  }

  Widget _buildTransactionCard(OrderModel order, {bool compact = false}) {
    final isCancelled = order.isCancelled;
    final isQris = order.isQrisOrDigitalPayment;
    final timeStr = DateFormat('HH:mm').format(order.createdAt);
    final totalQty = order.items.fold(0, (s, i) => s + i.quantity);

    final Color iconBg = isCancelled
        ? const Color(0xFFFEF2F2)
        : (isQris ? const Color(0xFFF5F3FF) : const Color(0xFFEFF6FF));
    final Color iconColor = isCancelled
        ? const Color(0xFFDC2626)
        : (isQris ? const Color(0xFF7C3AED) : const Color(0xFF2563EB));

    return Padding(
      padding: EdgeInsets.only(bottom: compact ? 8 : 10),
      child: Material(
        color: compact ? const Color(0xFFFAF6F0) : Colors.white,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => _showTransactionDetailSheet(order),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0xFFF1E8DF)),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: iconBg,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        isQris ? Icons.qr_code_2_rounded : Icons.payments_rounded,
                        color: iconColor,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            order.invoiceNumber.startsWith('#')
                                ? order.invoiceNumber
                                : '#${order.invoiceNumber}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: const Color(0xFF2B1B12),
                            ),
                          ),
                          Text(
                            '$timeStr • ${order.paymentMethodLabel} • ${order.customerName?.isNotEmpty == true ? order.customerName : "Pelanggan"}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 11.5,
                              color: const Color(0xFF9C7F6C),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          CurrencyFormatter.format(order.totalAmount),
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: isCancelled
                                ? const Color(0xFF8C7262)
                                : const Color(0xFF2B1B12),
                            decoration: isCancelled
                                ? TextDecoration.lineThrough
                                : TextDecoration.none,
                          ),
                        ),
                        const SizedBox(height: 4),
                        _statusBadge(order),
                      ],
                    ),
                  ],
                ),
                if (!compact) ...[
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 9),
                    child: Divider(height: 1, color: Color(0xFFF3EBE3)),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '$totalQty Item • ${order.isDineIn ? "Dine-In" : (order.isDelivery ? "Delivery" : "Takeaway")}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11.5,
                            color: const Color(0xFF9C7F6C),
                          ),
                        ),
                      ),
                      Text(
                        'Struk >',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: const Color(0xFF4A2E21),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  // =========================================================================
  // SMALL UI HELPERS
  // =========================================================================

  Widget _heroSubStat(String label, String value) {
    return Expanded(
      child: Column(
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 9.5,
              color: Colors.white.withOpacity(0.72),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionCard({
    required String title,
    Widget? trailing,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFF1E8DF)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0838220F),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: const Color(0xFF2B1B12),
                  ),
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }

  Widget _paymentBarRow({
    required IconData icon,
    required Color iconBg,
    required Color iconColor,
    required String label,
    required int count,
    required double amount,
    required double ratio,
  }) {
    return Column(
      children: [
        Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: iconBg,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, size: 18, color: iconColor),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF2B1B12),
                    ),
                  ),
                  Text(
                    '$count transaksi • ${(ratio * 100).toStringAsFixed(0)}%',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 11,
                      color: const Color(0xFF9C7F6C),
                    ),
                  ),
                ],
              ),
            ),
            Text(
              CurrencyFormatter.format(amount),
              style: GoogleFonts.plusJakartaSans(
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
                color: const Color(0xFF2B1B12),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: ratio,
            minHeight: 5,
            backgroundColor: const Color(0xFFF3EBE3),
            valueColor: AlwaysStoppedAnimation<Color>(iconColor),
          ),
        ),
      ],
    );
  }

  Widget _channelBox(String label, int count, double total, Color accent) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xFFFAF6F0),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFEFE5DB)),
        ),
        child: Column(
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: accent,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '$count trx',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
                color: const Color(0xFF2B1B12),
              ),
            ),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                CurrencyFormatter.formatCompact(total),
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF9C7F6C),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _statusBadge(OrderModel order) {
    final bg = order.isCompleted
        ? const Color(0xFFDCFCE7)
        : (order.isCancelled ? const Color(0xFFFEE2E2) : const Color(0xFFFEF3C7));
    final fg = order.isCompleted
        ? const Color(0xFF16A34A)
        : (order.isCancelled ? const Color(0xFFDC2626) : const Color(0xFFB45309));
    final text = order.isCompleted
        ? '✓ SELESAI'
        : (order.isCancelled ? '✕ BATAL' : order.status.toUpperCase());

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(
        text,
        style: GoogleFonts.plusJakartaSans(
          fontSize: 9,
          fontWeight: FontWeight.w800,
          color: fg,
        ),
      ),
    );
  }

  Widget _filterChip(String label, String? key) {
    final isSel = _filterKey == key;
    return GestureDetector(
      onTap: () => setState(() => _filterKey = key),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: isSel ? const Color(0xFF4A2E21) : Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: isSel ? const Color(0xFF4A2E21) : const Color(0xFFEFE5DB),
          ),
        ),
        child: Text(
          label,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: isSel ? Colors.white : const Color(0xFF7D695E),
          ),
        ),
      ),
    );
  }

  Widget _kvRow(
    String label,
    String value, {
    bool isBold = false,
    Color? valueColor,
  }) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12.5,
              color: const Color(0xFF8C7262),
              fontWeight: isBold ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          value,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 13,
            fontWeight: isBold ? FontWeight.w800 : FontWeight.w700,
            color: valueColor ?? const Color(0xFF2B1B12),
          ),
        ),
      ],
    );
  }

  Widget _sheetHandle() {
    return Center(
      child: Container(
        width: 40,
        height: 4,
        decoration: BoxDecoration(
          color: AppColors.borderSubtle,
          borderRadius: BorderRadius.circular(4),
        ),
      ),
    );
  }

  InputDecoration _inputDeco({String? prefix, required String hint}) {
    return InputDecoration(
      prefixText: prefix,
      hintText: hint,
      filled: true,
      fillColor: const Color(0xFFFAF6F0),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Color(0xFFE8DDD3)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Color(0xFF4A2E21), width: 1.4),
      ),
    );
  }
}
