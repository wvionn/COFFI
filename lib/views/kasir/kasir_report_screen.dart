import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../core/constants/app_colors.dart';
import '../../core/utils/currency_formatter.dart';
import '../../models/product_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/menu_provider.dart';
import '../../providers/order_provider.dart';
import '../../services/kasir_shift_service.dart';
import '../../services/local_sync_store.dart';
import '../../services/store_settings_service.dart';
import '../admin/widgets/admin_stock_mutation_report_view.dart';

class KasirReportScreen extends StatefulWidget {
  final int initialTabIndex;
  final bool openCloseShiftOnStart;
  final bool reopenAfterClose;

  const KasirReportScreen({
    super.key,
    this.initialTabIndex = 0,
    this.openCloseShiftOnStart = false,
    this.reopenAfterClose = false,
  });

  @override
  State<KasirReportScreen> createState() => _KasirReportScreenState();
}

class _KasirReportScreenState extends State<KasirReportScreen> {
  final KasirShiftService _shiftService = KasirShiftService.instance;
  late int _activeTabIndex;
  String? _mutationTypeFilter;
  final TextEditingController _mutationSearchController =
      TextEditingController();

  @override
  void initState() {
    super.initState();
    _activeTabIndex = widget.initialTabIndex.clamp(0, 1);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _shiftService.load();
      if (!mounted) return;
      final orderProvider = context.read<OrderProvider>();
      final menuProvider = context.read<MenuProvider>();
      await Future.wait([
        orderProvider.refreshOrders(),
        menuProvider.refreshProducts(),
      ]);
      if (!mounted) return;
      if (widget.openCloseShiftOnStart) {
        final cashSales = orderProvider.orders
            .where(
              (o) =>
                  _isToday(o.createdAt) &&
                  !o.isCancelled &&
                  !o.isWaitingValidation &&
                  o.isCashPayment,
            )
            .fold<double>(0.0, (sum, o) => sum + o.totalAmount);
        if (_shiftService.isClosed && widget.reopenAfterClose) {
          _showOpenNewShiftSheet();
        } else {
          _showCloseShiftSheet(
            _shiftService.openingCash + cashSales - _shiftService.totalCashOut,
            promptNewShiftAfterClose:
                widget.reopenAfterClose || _shiftService.isOver24Hours,
          );
        }
      }
    });
  }

  @override
  void dispose() {
    _mutationSearchController.dispose();
    super.dispose();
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
      text: CurrencyFormatter.formatNumber(_shiftService.openingCash),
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
                    _shiftService.updateOpeningCash(
                      CurrencyFormatter.parse(ctrl.text),
                    );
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

  void _showOpenNewShiftSheet() {
    final ctrl = TextEditingController(
      text: CurrencyFormatter.formatNumber(200000),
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
                'Buka Shift Baru & Isi Kas',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 16.5,
                  fontWeight: FontWeight.w800,
                  color: const Color(0xFF4A2E21),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Shift sebelumnya sudah ditutup. Masukkan modal kas awal untuk memulai shift baru.',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12,
                  color: const Color(0xFF9C7F6C),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'Modal Awal Kas Shift Baru (Rp)',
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
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF4A2E21),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: const Icon(Icons.lock_open_rounded, size: 18),
                  onPressed: () {
                    final amount = CurrencyFormatter.parse(ctrl.text);
                    _shiftService.openNewShift(amount);
                    Navigator.pop(ctx);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          'Shift baru dibuka dengan modal ${CurrencyFormatter.format(amount)}.',
                        ),
                        backgroundColor: const Color(0xFF16A34A),
                      ),
                    );
                  },
                  label: Text(
                    'Buka Shift Baru',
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
                decoration: _inputDeco(
                  hint: 'Keterangan (misal: Beli Es Batu)',
                ),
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
                    _shiftService.addCashOut(
                      ShiftPettyCashEntry(
                        id: DateTime.now().millisecondsSinceEpoch.toString(),
                        note: note.isEmpty ? 'Pengeluaran Operasional' : note,
                        amount: amt,
                        time: DateFormat('HH:mm').format(DateTime.now()),
                      ),
                    );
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

  void _showCloseShiftSheet(
    double expectedCash, {
    bool promptNewShiftAfterClose = false,
  }) {
    final ctrl = TextEditingController(
      text: CurrencyFormatter.formatNumber(
        _shiftService.countedPhysicalCash ?? expectedCash,
      ),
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
                          final physical = CurrencyFormatter.parse(ctrl.text);
                          final shouldOpenNew =
                              promptNewShiftAfterClose ||
                              _shiftService.isOver24Hours;
                          _shiftService.closeShift(physical);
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
                          if (shouldOpenNew) {
                            _showOpenNewShiftSheet();
                          }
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

  // =========================================================================
  // MAIN BUILD
  // =========================================================================

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final orderProvider = context.watch<OrderProvider>();
    final menuProvider = context.watch<MenuProvider>();

    final cashierName = (auth.currentProfile?.fullName ?? 'Kasir COFFI')
        .replaceAll(RegExp(r'\s*\(.*?\)'), '')
        .trim();

    final todayAllOrders =
        orderProvider.orders.where((o) => _isToday(o.createdAt)).toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    final todayValidOrders = todayAllOrders
        .where((o) => !o.isCancelled && !o.isWaitingValidation)
        .toList();
    final todayCancelledOrders = todayAllOrders
        .where((o) => o.isCancelled)
        .toList();
    final todayCompletedOrders = todayAllOrders
        .where((o) => o.isCompleted)
        .toList();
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
    final avgOrderValue = todayValidOrders.isEmpty
        ? 0.0
        : totalSales / todayValidOrders.length;
    final cancelledTotal = todayCancelledOrders.fold<double>(
      0.0,
      (sum, o) => sum + o.totalAmount,
    );

    // Payment method breakdown
    final cashOrders = todayValidOrders.where((o) => o.isCashPayment).toList();
    final qrisOrders = todayValidOrders
        .where(
          (o) =>
              o.resolvedPaymentMethod == 'qris' ||
              o.resolvedPaymentMethod == 'cashless',
        )
        .toList();
    final transferOrders = todayValidOrders
        .where((o) => o.resolvedPaymentMethod == 'transfer')
        .toList();

    final cashTotal = cashOrders.fold<double>(0.0, (s, o) => s + o.totalAmount);
    final qrisTotal = qrisOrders.fold<double>(0.0, (s, o) => s + o.totalAmount);
    final transferTotal = transferOrders.fold<double>(
      0.0,
      (s, o) => s + o.totalAmount,
    );

    // Order type breakdown (Dine-In & Takeaway)
    final dineInOrders = todayValidOrders.where((o) => o.isDineIn).toList();
    final takeawayOrders = todayValidOrders.where((o) => !o.isDineIn).toList();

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

    final dateLabel = DateFormat('EEE, dd MMM yyyy').format(DateTime.now());

    return ListenableBuilder(
      listenable: _shiftService,
      builder: (context, _) {
        final totalCashOut = _shiftService.totalCashOut;
        final expectedCash =
            _shiftService.openingCash + cashTotal - totalCashOut;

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
                    child: Row(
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
                          onPressed: () async {
                            await Future.wait([
                              orderProvider.refreshOrders(),
                              menuProvider.refreshProducts(),
                            ]);
                          },
                          icon: const Icon(
                            Icons.refresh_rounded,
                            color: Color(0xFF4A2E21),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              // Segmented Tab Switcher: Ringkasan Shift | Mutasi Stok
              Container(
                color: Colors.white,
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEDE4DA),
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: _buildReportTabPill(
                          label: 'Ringkasan Shift',
                          index: 0,
                        ),
                      ),
                      Expanded(
                        child: _buildReportTabPill(
                          label: 'Mutasi Stok',
                          index: 1,
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // Body (Shift Report or Mutasi Stok)
              Expanded(
                child: _activeTabIndex == 0
                    ? RefreshIndicator(
                        color: const Color(0xFF4A2E21),
                        onRefresh: () => orderProvider.refreshOrders(),
                        child: _buildSummaryBody(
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
                          dineInTotal: dineInOrders.fold(
                            0.0,
                            (s, o) => s + o.totalAmount,
                          ),
                          takeawayCount: takeawayOrders.length,
                          takeawayTotal: takeawayOrders.fold(
                            0.0,
                            (s, o) => s + o.totalAmount,
                          ),
                          topProducts: topProducts.take(5).toList(),
                        ),
                      )
                    : _buildKasirStockMutationTab(menuProvider),
              ),
            ],
          ),
        );
      },
    );
  }

  // =========================================================================
  // RINGKASAN SHIFT & PENJUALAN HARI INI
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
    required List<MapEntry<String, ({int qty, double rev})>> topProducts,
  }) {
    final denom = totalSales > 0 ? totalSales : 1.0;

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 30),
      children: [
        // 0. ALERT SHIFT > 24 JAM ATAU SHIFT SUDAH DITUTUP
        if (_shiftService.isOver24Hours) ...[
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFFFFBEB),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0xFFFCD34D)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.schedule_rounded,
                      color: Color(0xFFD97706),
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Shift Lewat 24 Jam — Wajib Lanjut Shift',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: const Color(0xFF92400E),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Shift dibuka sejak ${DateFormat('dd MMM HH:mm').format(_shiftService.openedAt)} dan belum ditutup. Pilih Lanjut Shift atau tutup shift dulu untuk membuka modal shift baru.',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11.5,
                    color: const Color(0xFF78350F),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          _shiftService.continueShift();
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Shift dilanjutkan.'),
                              backgroundColor: Color(0xFF4A2E21),
                            ),
                          );
                        },
                        style: OutlinedButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: const Color(0xFF92400E),
                          side: const BorderSide(color: Color(0xFFF59E0B)),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: const Text(
                          'Lanjut Shift',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: () => _showCloseShiftSheet(
                          expectedCash,
                          promptNewShiftAfterClose: true,
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF4A2E21),
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: const Text(
                          'Tutup & Buka Baru',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
        ] else if (_shiftService.isClosed) ...[
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFECFDF5),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0xFFBBF7D0)),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.check_circle_rounded,
                  color: Color(0xFF16A34A),
                  size: 20,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Shift sudah ditutup. Buka shift baru dan isi modal kas untuk memulai sesi baru.',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF14532D),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  onPressed: _showOpenNewShiftSheet,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF16A34A),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text(
                    'Buka Shift',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
        ],

        // 1. HERO TOTAL PENJUALAN HARI INI
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF5A3726), Color(0xFF42271B), Color(0xFF2F1B12)],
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
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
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
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    _heroSubStat(
                      'Subtotal',
                      CurrencyFormatter.formatCompact(totalSubtotal),
                    ),
                    _heroSubStat(
                      StoreSettingsService.instance.isTaxEnabled
                          ? '${StoreSettingsService.instance.taxLabel} ${StoreSettingsService.instance.formattedRate}%'
                          : 'Pajak Off',
                      CurrencyFormatter.formatCompact(totalTax),
                    ),
                    _heroSubStat('Item Terjual', '$totalItemsSold'),
                    _heroSubStat(
                      'Rata-rata',
                      CurrencyFormatter.formatCompact(avgOrderValue),
                    ),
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
              _kvRow(
                'Modal Awal Kasir',
                CurrencyFormatter.format(_shiftService.openingCash),
              ),
              const SizedBox(height: 6),
              _kvRow(
                'Penjualan Tunai Masuk',
                '+ ${CurrencyFormatter.format(cashTotal)}',
                valueColor: const Color(0xFF16A34A),
              ),
              const SizedBox(height: 6),
              _kvRow(
                'Kas Keluar / Petty Cash (${_shiftService.cashOutEntries.length})',
                '- ${CurrencyFormatter.format(totalCashOut)}',
                valueColor: totalCashOut > 0
                    ? const Color(0xFFDC2626)
                    : const Color(0xFF8C7262),
              ),
              if (_shiftService.cashOutEntries.isNotEmpty) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFAF6F0),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    children: _shiftService.cashOutEntries.map((entry) {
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
                              onTap: () =>
                                  _shiftService.removeCashOut(entry.id),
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
              if (_shiftService.countedPhysicalCash != null) ...[
                const SizedBox(height: 6),
                _kvRow(
                  'Uang Fisik Terhitung',
                  CurrencyFormatter.format(_shiftService.countedPhysicalCash!),
                  isBold: true,
                ),
                const SizedBox(height: 6),
                Builder(
                  builder: (_) {
                    final diff =
                        _shiftService.countedPhysicalCash! - expectedCash;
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
                      onPressed: _shiftService.isClosed
                          ? _showOpenNewShiftSheet
                          : () => _showCloseShiftSheet(
                              expectedCash,
                              promptNewShiftAfterClose:
                                  _shiftService.isOver24Hours,
                            ),
                      icon: Icon(
                        _shiftService.isClosed
                            ? Icons.lock_open_rounded
                            : Icons.fact_check_rounded,
                        size: 16,
                      ),
                      label: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          _shiftService.isClosed
                              ? 'Buka Shift Baru'
                              : 'Hitung Shift',
                        ),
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

        // 4. TIPE LAYANAN & STATUS PESANAN (DINE-IN & TAKEAWAY SAJA)
        _sectionCard(
          title: 'Tipe Layanan & Audit Status',
          child: Column(
            children: [
              Row(
                children: [
                  _channelBox(
                    'Dine-In',
                    dineInCount,
                    dineInTotal,
                    const Color(0xFFB45309),
                  ),
                  const SizedBox(width: 10),
                  _channelBox(
                    'Takeaway',
                    takeawayCount,
                    takeawayTotal,
                    const Color(0xFF7C3AED),
                  ),
                ],
              ),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Divider(height: 1, color: Color(0xFFF3EBE3)),
              ),
              _kvRow(
                'Pesanan Selesai',
                '$completedCount transaksi',
                valueColor: const Color(0xFF16A34A),
              ),
              const SizedBox(height: 5),
              _kvRow(
                'Pesanan Masih Berjalan',
                '$activeCount transaksi',
                valueColor: const Color(0xFFD97706),
              ),
              const SizedBox(height: 5),
              _kvRow(
                'Void / Dibatalkan ($cancelledCount)',
                CurrencyFormatter.format(cancelledTotal),
                valueColor: cancelledCount > 0
                    ? const Color(0xFFDC2626)
                    : const Color(0xFF8C7262),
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
      ],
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

  Widget _buildReportTabPill({required String label, required int index}) {
    final isSelected = _activeTabIndex == index;
    return GestureDetector(
      onTap: () {
        if (_activeTabIndex == index) return;
        setState(() => _activeTabIndex = index);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFF4A2E21) : Colors.transparent,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 12.5,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
            color: isSelected ? Colors.white : const Color(0xFF5D4638),
          ),
        ),
      ),
    );
  }

  Widget _buildKasirStockMutationTab(MenuProvider menuProvider) {
    final query = _mutationSearchController.text.trim().toLowerCase();
    final productNameById = <String, String>{
      for (final p in menuProvider.products) p.id: p.name.toLowerCase(),
    };
    final filtered = menuProvider.stockMovements.where((m) {
      if (_mutationTypeFilter != null && m.type != _mutationTypeFilter) {
        return false;
      }
      if (query.isNotEmpty) {
        final mappedName = productNameById[m.productId] ?? '';
        return m.productName.toLowerCase().contains(query) ||
            mappedName.contains(query) ||
            (m.actorName?.toLowerCase().contains(query) ?? false) ||
            (m.notes?.toLowerCase().contains(query) ?? false);
      }
      return true;
    }).toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    return ValueListenableBuilder<SyncStatusSnapshot>(
      valueListenable: menuProvider.syncStatusListenable,
      builder: (context, syncSnap, _) => AdminStockMutationReportView(
        movements: filtered,
        products: menuProvider.products,
        syncStatus: syncSnap,
        onSyncNow: () async {
          await menuProvider.syncPendingNow();
        },
        onRefresh: () => menuProvider.refreshProducts(),
        topActionWidget: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Container(
                    height: 44,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFFEFE5DB)),
                    ),
                    child: TextField(
                      controller: _mutationSearchController,
                      onChanged: (_) => setState(() {}),
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13,
                        color: const Color(0xFF4A2E21),
                      ),
                      decoration: InputDecoration(
                        prefixIcon: const Icon(
                          Icons.search_rounded,
                          size: 18,
                          color: Color(0xFFA88D7B),
                        ),
                        suffixIcon: _mutationSearchController.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(
                                  Icons.close_rounded,
                                  size: 17,
                                  color: Color(0xFFA88D7B),
                                ),
                                onPressed: () {
                                  _mutationSearchController.clear();
                                  setState(() {});
                                },
                              )
                            : null,
                        hintText: 'Cari produk, catatan, atau staf...',
                        hintStyle: GoogleFonts.plusJakartaSans(
                          fontSize: 12.5,
                          color: const Color(0xFFBBA89A),
                        ),
                        border: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 11,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton.icon(
                  onPressed: menuProvider.products.isEmpty
                      ? null
                      : () => _showKasirStockAdjustSheet(menuProvider),
                  icon: const Icon(Icons.tune_rounded, size: 16),
                  label: Text(
                    'Catat',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF4A2E21),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 11,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _buildMutationFilterChip('Semua', null),
                  const SizedBox(width: 6),
                  _buildMutationFilterChip('Masuk (IN)', 'in'),
                  const SizedBox(width: 6),
                  _buildMutationFilterChip('Keluar (OUT)', 'out'),
                  const SizedBox(width: 6),
                  _buildMutationFilterChip('Opname (ADJ)', 'adjustment'),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMutationFilterChip(String label, String? typeValue) {
    final isSelected = _mutationTypeFilter == typeValue;
    return GestureDetector(
      onTap: () => setState(() => _mutationTypeFilter = typeValue),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFF4A2E21) : Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: isSelected
                ? const Color(0xFF4A2E21)
                : const Color(0xFFEFE5DB),
          ),
        ),
        child: Text(
          label,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: isSelected ? Colors.white : const Color(0xFF7D695E),
          ),
        ),
      ),
    );
  }

  void _showKasirStockAdjustSheet(MenuProvider menuProvider) {
    if (menuProvider.products.isEmpty) return;
    ProductModel selected = menuProvider.products.first;
    bool isRestock = true;
    final qtyCtrl = TextEditingController(text: '10');
    final notesCtrl = TextEditingController(text: 'Restock counter kasir');

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Container(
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
                  const SizedBox(height: 14),
                  Text(
                    'Catat Mutasi Stok (Kasir)',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w800,
                      color: const Color(0xFF4A2E21),
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: selected.id,
                    decoration: _inputDeco(hint: 'Pilih Produk'),
                    items: menuProvider.products
                        .map(
                          (p) => DropdownMenuItem<String>(
                            value: p.id,
                            child: Text(
                              '${p.name} (Stok: ${p.stock})',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (val) {
                      if (val == null) return;
                      final match = menuProvider.products.firstWhere(
                        (p) => p.id == val,
                      );
                      setModalState(() {
                        selected = match;
                        if (!isRestock) {
                          qtyCtrl.text = match.stock.toString();
                        }
                      });
                    },
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: ChoiceChip(
                          label: const Center(child: Text('Restock (+IN)')),
                          selected: isRestock,
                          selectedColor: const Color(0xFFDCFCE7),
                          onSelected: (_) {
                            setModalState(() {
                              isRestock = true;
                              qtyCtrl.text = '10';
                              notesCtrl.text = 'Restock counter kasir';
                            });
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ChoiceChip(
                          label: const Center(child: Text('Opname (ADJ)')),
                          selected: !isRestock,
                          selectedColor: const Color(0xFFFEF3C7),
                          onSelected: (_) {
                            setModalState(() {
                              isRestock = false;
                              qtyCtrl.text = selected.stock.toString();
                              notesCtrl.text = 'Penyesuaian stok kasir';
                            });
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    isRestock
                        ? 'Jumlah Tambahan (${selected.displayUnit})'
                        : 'Stok Fisik Aktual (${selected.displayUnit})',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF4A2E21),
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: qtyCtrl,
                    keyboardType: TextInputType.number,
                    decoration: _inputDeco(hint: '0'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: notesCtrl,
                    decoration: _inputDeco(hint: 'Catatan alasan mutasi'),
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
                      onPressed: () async {
                        final qty = int.tryParse(qtyCtrl.text.trim()) ?? 0;
                        final reason = notesCtrl.text.trim();
                        if (isRestock && qty <= 0) return;
                        Navigator.pop(ctx);
                        if (isRestock) {
                          await menuProvider.restockProduct(
                            productId: selected.id,
                            quantity: qty,
                            buyCost: selected.costPrice * qty,
                            notes: reason.isEmpty
                                ? 'Restock counter kasir'
                                : reason,
                          );
                        } else {
                          await menuProvider.stockOpname(
                            productId: selected.id,
                            actualPhysicalStock: qty.clamp(0, 999999),
                            reason: reason.isEmpty
                                ? 'Penyesuaian stok kasir'
                                : reason,
                          );
                        }
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                isRestock
                                    ? 'Restock ${selected.name} (+$qty) tercatat di mutasi stok.'
                                    : 'Penyesuaian stok ${selected.name} menjadi $qty tercatat.',
                              ),
                              backgroundColor: const Color(0xFF16A34A),
                            ),
                          );
                        }
                      },
                      child: Text(
                        'Simpan Mutasi Stok',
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
        ),
      ),
    );
  }
}
