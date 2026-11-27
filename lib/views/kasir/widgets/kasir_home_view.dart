import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../models/order_model.dart';
import '../../../models/product_model.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/menu_provider.dart';
import '../../../providers/order_provider.dart';
import '../../../services/kasir_shift_service.dart';
import '../../admin/widgets/admin_header.dart';
import '../kasir_report_screen.dart';

class KasirHomeView extends StatelessWidget {
  final VoidCallback onOpenKasirPos;
  final VoidCallback onOpenBarcodeScanner;
  final VoidCallback onOpenAntrean;
  final VoidCallback onOpenLaporan;
  final VoidCallback? onContinueShift;
  final VoidCallback? onCloseShiftThenReopen;

  const KasirHomeView({
    super.key,
    required this.onOpenKasirPos,
    required this.onOpenBarcodeScanner,
    required this.onOpenAntrean,
    required this.onOpenLaporan,
    this.onContinueShift,
    this.onCloseShiftThenReopen,
  });

  String _greetingText() {
    final hour = DateTime.now().hour;
    if (hour < 11) return 'Selamat Pagi';
    if (hour < 15) return 'Selamat Siang';
    if (hour < 18) return 'Selamat Sore';
    return 'Selamat Malam';
  }

  bool _isToday(DateTime dt) {
    final now = DateTime.now();
    return dt.year == now.year && dt.month == now.month && dt.day == now.day;
  }

  void _showLowStockSheet(BuildContext context, List<ProductModel> lowItems) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.borderSubtle,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Peringatan Stok Menipis',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 16.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.espressoDark,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Informasikan ke Admin/Dapur jika stok perlu restock segera.',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12,
                  color: AppColors.textMuted,
                ),
              ),
              const SizedBox(height: 14),
              if (lowItems.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Center(
                    child: Text(
                      'Semua stok produk saat ini dalam kondisi aman.',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.matchaGreen,
                      ),
                    ),
                  ),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 300),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: lowItems.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, idx) {
                      final p = lowItems[idx];
                      final isOut = p.isOutOfStock;
                      return Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFAF6F0),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isOut
                                ? const Color(0xFFFECACA)
                                : const Color(0xFFFDE68A),
                          ),
                        ),
                        child: Row(
                          children: [
                            AdminProductImage(
                              imageUrl: p.imageUrl,
                              size: 44,
                              borderRadius: 10,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    p.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.espressoDark,
                                    ),
                                  ),
                                  Text(
                                    'Batas minimal: ${p.minStock} ${p.displayUnit}',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 11,
                                      color: AppColors.textMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: isOut
                                    ? const Color(0xFFFEE2E2)
                                    : const Color(0xFFFEF3C7),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                isOut ? 'HABIS' : 'Sisa ${p.stock}',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: isOut
                                      ? const Color(0xFFDC2626)
                                      : const Color(0xFFB45309),
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) =>
                            const KasirReportScreen(initialTabIndex: 1),
                      ),
                    );
                  },
                  icon: const Icon(Icons.swap_vert_rounded, size: 18),
                  label: Text(
                    'Lihat Riwayat Mutasi & Penyesuaian Stok',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF4A2E21),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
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

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final menu = context.watch<MenuProvider>();
    final orderProvider = context.watch<OrderProvider>();

    final cashierName = (auth.currentProfile?.fullName ?? 'Kasir COFFI')
        .replaceAll(RegExp(r'\s*\(.*?\)'), '')
        .trim();
    final nameParts =
        cashierName.split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
    final firstName = nameParts.isNotEmpty ? nameParts.first : 'Kasir';

    final todayAllOrders = orderProvider.orders
        .where((o) => _isToday(o.createdAt))
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    final todayValidOrders = todayAllOrders
        .where((o) => !o.isCancelled && !o.isWaitingValidation)
        .toList();

    final todayOmzet = todayValidOrders.fold<double>(
      0.0,
      (sum, o) => sum + o.totalAmount,
    );
    final todayCash = todayValidOrders
        .where((o) => o.isCashPayment)
        .fold<double>(0.0, (sum, o) => sum + o.totalAmount);
    final todayNonCash = todayValidOrders
        .where((o) => o.isQrisOrDigitalPayment)
        .fold<double>(0.0, (sum, o) => sum + o.totalAmount);

    final waitingCount = orderProvider.waitingValidationOrders.length;
    final activeQueueCount = orderProvider.activeOrders.length;
    final lowStockItems = menu.lowStockProducts;
    final dateStr = DateFormat('EEE, dd MMM yyyy').format(DateTime.now());
    final timeFmt = DateFormat('HH:mm');

    return ListenableBuilder(
      listenable: KasirShiftService.instance,
      builder: (context, _) {
        final shift = KasirShiftService.instance;
        final isOver24 = shift.isOver24Hours;
        final isClosed = shift.isClosed;
        final badgeBg = isOver24
            ? const Color(0xFFFEF3C7)
            : (isClosed ? const Color(0xFFF3F4F6) : const Color(0xFFDCFCE7));
        final badgeBorder = isOver24
            ? const Color(0xFFFDE68A)
            : (isClosed ? const Color(0xFFE5E7EB) : const Color(0xFFBBF7D0));
        final badgeDot = isOver24
            ? const Color(0xFFD97706)
            : (isClosed ? const Color(0xFF6B7280) : const Color(0xFF16A34A));
        final badgeTextColor = isOver24
            ? const Color(0xFFB45309)
            : (isClosed ? const Color(0xFF4B5563) : const Color(0xFF15803D));
        final badgeLabel = isOver24
            ? 'LANJUT SHIFT'
            : (isClosed
                ? 'SHIFT DITUTUP'
                : (shift.wasContinued ? 'LANJUT SHIFT' : 'SHIFT AKTIF'));

        return RefreshIndicator(
      color: AppColors.roastedCoffee,
      onRefresh: () async {
        await Future.wait([
          menu.refreshProducts(),
          orderProvider.refreshOrders(),
        ]);
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 160),
        children: [
          // Header Greeting & Active Shift Status
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: const Color(0xFF4A2E21),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: const Icon(
                  Icons.coffee_rounded,
                  color: Colors.white,
                  size: 22,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${_greetingText()}, $firstName',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: const Color(0xFF4A2E21),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Beranda Kasir • $dateStr',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF9C7F6C),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: badgeBorder),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: badgeDot,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      badgeLabel,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                        color: badgeTextColor,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          // Over-24-Hour Shift Warning Banner (Wajib Lanjut Shift atau Tutup Shift & Buka Modal Kas Baru)
          if (isOver24) ...[
            const SizedBox(height: 12),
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
                          'Shift Sudah Lewat 24 Jam — Wajib Lanjut Shift',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: const Color(0xFF92400E),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Shift belum ditutup sejak ${DateFormat('dd MMM HH:mm').format(shift.openedAt)}. Pilih Lanjut Shift atau tutup shift terlebih dahulu lalu isi modal kas baru.',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 11.5,
                      height: 1.35,
                      color: const Color(0xFF78350F),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: onContinueShift ??
                              () => KasirShiftService.instance.continueShift(),
                          style: OutlinedButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: const Color(0xFF92400E),
                            side: const BorderSide(color: Color(0xFFF59E0B)),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 9,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: const FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              'Lanjut Shift',
                              style: TextStyle(fontWeight: FontWeight.w800),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ElevatedButton(
                          onPressed: onCloseShiftThenReopen ?? onOpenLaporan,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF4A2E21),
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 9,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: const FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              'Tutup & Buka Baru',
                              style: TextStyle(fontWeight: FontWeight.w800),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 16),

          // Standout Shift Omzet Hero Card
          Container(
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
            child: Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(24),
              child: InkWell(
                borderRadius: BorderRadius.circular(24),
                onTap: onOpenLaporan,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.account_balance_wallet_rounded,
                            color: Color(0xFFFBE7CE),
                            size: 16,
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text(
                              'OMZET SHIFT HARI INI',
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
                          Text(
                            '${todayValidOrders.length} Transaksi',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFFFDE68A),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          CurrencyFormatter.format(todayOmzet),
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 28,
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
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.11),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Tunai ${CurrencyFormatter.formatCompact(todayCash)} • Non-Tunai ${CurrencyFormatter.formatCompact(todayNonCash)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFFF6E7D8),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.arrow_forward_rounded,
                              size: 15,
                              color: Color(0xFFFDE68A),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          const SizedBox(height: 14),

          // 3 Live Operational Status Cards
          Row(
            children: [
              Expanded(
                child: _buildMiniStatCard(
                  icon: Icons.notifications_active_rounded,
                  label: 'Validasi',
                  value: '$waitingCount',
                  accent: waitingCount > 0
                      ? const Color(0xFFDC2626)
                      : const Color(0xFF4A2E21),
                  bg: waitingCount > 0
                      ? const Color(0xFFFEF2F2)
                      : Colors.white,
                  onTap: onOpenAntrean,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildMiniStatCard(
                  icon: Icons.receipt_long_rounded,
                  label: 'Antrean',
                  value: '$activeQueueCount',
                  accent: const Color(0xFF2563EB),
                  bg: Colors.white,
                  onTap: onOpenAntrean,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildMiniStatCard(
                  icon: Icons.warning_amber_rounded,
                  label: 'Stok Tipis',
                  value: '${lowStockItems.length}',
                  accent: lowStockItems.isNotEmpty
                      ? const Color(0xFFD97706)
                      : const Color(0xFF16A34A),
                  bg: lowStockItems.isNotEmpty
                      ? const Color(0xFFFFFBEB)
                      : Colors.white,
                  onTap: () => _showLowStockSheet(context, lowStockItems),
                ),
              ),
            ],
          ),

          const SizedBox(height: 20),

          // Quick Actions Grid (2x2)
          Text(
            'AKSI CEPAT KASIR',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.8,
              color: const Color(0xFF9C7F6C),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _buildQuickActionTile(
                  icon: Icons.point_of_sale_rounded,
                  iconBg: const Color(0xFF4A2E21),
                  iconColor: Colors.white,
                  title: 'Transaksi',
                  subtitle: 'Katalog POS',
                  onTap: onOpenKasirPos,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildQuickActionTile(
                  icon: Icons.qr_code_scanner_rounded,
                  iconBg: const Color(0xFF1E232A),
                  iconColor: Colors.white,
                  title: 'Scan SKU',
                  subtitle: 'Pindai barcode',
                  onTap: onOpenBarcodeScanner,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _buildQuickActionTile(
                  icon: Icons.queue_rounded,
                  iconBg: const Color(0xFFFFF7ED),
                  iconColor: const Color(0xFFEA580C),
                  title: 'Antrean Dapur',
                  subtitle: '$activeQueueCount aktif',
                  onTap: onOpenAntrean,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildQuickActionTile(
                  icon: Icons.bar_chart_rounded,
                  iconBg: const Color(0xFFECFDF5),
                  iconColor: const Color(0xFF16A34A),
                  title: 'Laporan Shift',
                  subtitle: 'Omzet hari ini',
                  onTap: onOpenLaporan,
                ),
              ),
            ],
          ),

          const SizedBox(height: 22),

          // Recent Transactions Today Preview
          Row(
            children: [
              Expanded(
                child: Text(
                  'TRANSAKSI TERBARU HARI INI',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                    color: const Color(0xFF9C7F6C),
                  ),
                ),
              ),
              TextButton(
                onPressed: onOpenLaporan,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Text(
                  'Lihat Semua →',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: const Color(0xFF4A2E21),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (todayAllOrders.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFFEFE5DB)),
              ),
              child: Column(
                children: [
                  const Icon(
                    Icons.receipt_long_outlined,
                    size: 32,
                    color: Color(0xFFB8A394),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Belum ada transaksi hari ini',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF4A2E21),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Ketuk "Transaksi" atau "Scan SKU" untuk pesanan baru.',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 11.5,
                      color: const Color(0xFF9C7F6C),
                    ),
                  ),
                ],
              ),
            )
          else
            ...todayAllOrders.take(3).map(
                  (order) => _buildRecentOrderTile(
                    order: order,
                    timeText: timeFmt.format(order.createdAt),
                    onTap: onOpenLaporan,
                  ),
                ),
        ],
      ),
    );
      },
    );
  }

  Widget _buildMiniStatCard({
    required IconData icon,
    required String label,
    required String value,
    required Color accent,
    required Color bg,
    required VoidCallback onTap,
  }) {
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFEFE5DB)),
          ),
          child: Column(
            children: [
              Icon(icon, size: 20, color: accent),
              const SizedBox(height: 6),
              Text(
                value,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: accent,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF8C7262),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildQuickActionTile({
    required IconData icon,
    required Color iconBg,
    required Color iconColor,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFEFE5DB)),
            boxShadow: const [
              BoxShadow(
                color: Color(0x0838220F),
                blurRadius: 10,
                offset: Offset(0, 3),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: iconBg,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(icon, color: iconColor, size: 18),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        title,
                        maxLines: 1,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: const Color(0xFF2B1B12),
                        ),
                      ),
                    ),
                    const SizedBox(height: 2),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        subtitle,
                        maxLines: 1,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFF9C7F6C),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRecentOrderTile({
    required OrderModel order,
    required String timeText,
    required VoidCallback onTap,
  }) {
    final isCancelled = order.isCancelled;
    final statusColor = order.isCompleted
        ? const Color(0xFF16A34A)
        : (isCancelled ? const Color(0xFFDC2626) : const Color(0xFFD97706));
    final statusBg = order.isCompleted
        ? const Color(0xFFDCFCE7)
        : (isCancelled ? const Color(0xFFFEE2E2) : const Color(0xFFFEF3C7));
    final statusLabel = order.isCompleted
        ? 'SELESAI'
        : (isCancelled ? 'BATAL' : order.status.toUpperCase());

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFEFE5DB)),
            ),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: order.isQrisOrDigitalPayment
                        ? const Color(0xFFF5F3FF)
                        : const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(
                    order.isQrisOrDigitalPayment
                        ? Icons.qr_code_2_rounded
                        : Icons.payments_rounded,
                    size: 19,
                    color: order.isQrisOrDigitalPayment
                        ? const Color(0xFF7C3AED)
                        : const Color(0xFF2563EB),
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
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: const Color(0xFF2B1B12),
                        ),
                      ),
                      Text(
                        '$timeText • ${order.paymentMethodLabel} • ${order.customerName?.isNotEmpty == true ? order.customerName : "Pelanggan"}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11,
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
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: isCancelled
                            ? const Color(0xFF8C7262)
                            : const Color(0xFF2B1B12),
                        decoration: isCancelled
                            ? TextDecoration.lineThrough
                            : TextDecoration.none,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: statusBg,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        statusLabel,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                          color: statusColor,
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
}
