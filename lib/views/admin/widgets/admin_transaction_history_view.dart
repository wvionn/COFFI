import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../models/order_model.dart';

class AdminTransactionHistoryView extends StatelessWidget {
  final List<OrderModel> orders;
  final double totalOmset;
  final int visibleLimit;
  final String lastUpdateTime;
  final Future<void> Function() onRefresh;
  final VoidCallback onLoadMore;
  final ValueChanged<OrderModel> onOrderTap;

  const AdminTransactionHistoryView({
    super.key,
    required this.orders,
    required this.totalOmset,
    required this.visibleLimit,
    required this.lastUpdateTime,
    required this.onRefresh,
    required this.onLoadMore,
    required this.onOrderTap,
  });

  String _formatCompactOmzet(double amount) {
    if (amount >= 1000000) {
      final inM = amount / 1000000;
      return '${inM.toStringAsFixed(1)}M';
    }
    if (amount >= 1000) {
      final inK = amount / 1000;
      final formatted =
          inK % 1 == 0 ? inK.toStringAsFixed(0) : inK.toStringAsFixed(1);
      return '${formatted}k';
    }
    return CurrencyFormatter.formatNumber(amount);
  }

  String _formatInvoiceTitle(String rawInvoice) {
    final trimmed = rawInvoice.trim();
    if (trimmed.isEmpty) return '#CF-0000';
    return trimmed.startsWith('#') ? trimmed : '#$trimmed';
  }

  ({String label, IconData? icon, Color bg, Color fg}) _statusMeta(
    OrderModel order,
  ) {
    if (order.isCompleted) {
      return (
        label: 'SELESAI',
        icon: Icons.check_rounded,
        bg: const Color(0xFFDCFCE7),
        fg: const Color(0xFF15803D),
      );
    }
    if (order.isCancelled) {
      return (
        label: 'BATAL',
        icon: Icons.close_rounded,
        bg: const Color(0xFFFEE2E2),
        fg: const Color(0xFFB91C1C),
      );
    }
    if (order.isReady) {
      return (
        label: 'SIAP',
        icon: Icons.done_all_rounded,
        bg: const Color(0xFFDBEAFE),
        fg: const Color(0xFF1D4ED8),
      );
    }
    if (order.isDelivering) {
      return (
        label: 'DIKIRIM',
        icon: Icons.delivery_dining_rounded,
        bg: const Color(0xFFE0E7FF),
        fg: const Color(0xFF4338CA),
      );
    }
    if (order.isProcessing) {
      return (
        label: 'DIPROSES',
        icon: Icons.local_fire_department_rounded,
        bg: const Color(0xFFFEF3C7),
        fg: const Color(0xFF92400E),
      );
    }
    if (order.isWaitingValidation) {
      return (
        label: 'VALIDASI',
        icon: Icons.hourglass_top_rounded,
        bg: const Color(0xFFFEF3C7),
        fg: const Color(0xFF92400E),
      );
    }
    return (
      label: 'PENDING',
      icon: Icons.schedule_rounded,
      bg: const Color(0xFFFEF3C7),
      fg: const Color(0xFF92400E),
    );
  }

  List<Widget> _buildResponsiveOrderRows(
    List<OrderModel> visibleOrders,
    DateFormat timeFormat,
    int columns,
  ) {
    if (columns <= 1) {
      return visibleOrders
          .map((order) => _buildTransactionCard(order, timeFormat))
          .toList();
    }

    final rows = <Widget>[];
    for (int i = 0; i < visibleOrders.length; i += columns) {
      final rowItems = <Widget>[];
      for (int c = 0; c < columns; c++) {
        if (c > 0) {
          rowItems.add(const SizedBox(width: 14));
        }
        final idx = i + c;
        if (idx < visibleOrders.length) {
          rowItems.add(
            Expanded(
              child: _buildTransactionCard(visibleOrders[idx], timeFormat),
            ),
          );
        } else {
          rowItems.add(const Expanded(child: SizedBox.shrink()));
        }
      }
      rows.add(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: rowItems,
        ),
      );
    }
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final visibleOrders = orders.take(visibleLimit).toList();
    final hasMore = orders.length > visibleLimit;
    final timeFormat = DateFormat('HH:mm');
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final isDesktop = width > 1024;
        final isTablet = width >= 600 && width <= 1024;
        final horizontalPad = isDesktop ? 32.0 : (isTablet ? 24.0 : 16.0);
        final columns = isDesktop ? 3 : (isTablet ? 2 : 1);
        final stackKpi = width < 340 || (width < 420 && textScale > 1.35);

        final totalOrderCard = _buildKpiCard(
          icon: Icons.receipt_long_rounded,
          iconBg: const Color(0xFFF5EFE9),
          iconColor: const Color(0xFF4A2E21),
          label: 'TOTAL ORDER',
          value: '${orders.length}',
          valueColor: const Color(0xFF2B1B12),
        );
        final omzetCard = _buildKpiCard(
          icon: Icons.shopping_bag_rounded,
          iconBg: const Color(0xFFECFDF5),
          iconColor: const Color(0xFF15803D),
          label: 'OMZET',
          value: _formatCompactOmzet(totalOmset),
          valueColor: const Color(0xFF15803D),
        );

        return RefreshIndicator(
          color: const Color(0xFF4A2E21),
          onRefresh: onRefresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              horizontalPad,
              16,
              horizontalPad,
              28 + bottomInset,
            ),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1140),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // 2 KPI Summary Cards: TOTAL ORDER & OMZET
                      if (stackKpi) ...[
                        totalOrderCard,
                        const SizedBox(height: 12),
                        omzetCard,
                      ] else
                        Row(
                          children: [
                            Expanded(child: totalOrderCard),
                            const SizedBox(width: 14),
                            Expanded(child: omzetCard),
                          ],
                        ),

                      const SizedBox(height: 18),

                      // Section Header: AKTIVITAS TERBARU + Terakhir update
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          Text(
                            'AKTIVITAS TERBARU',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.8,
                              color: AppColors.textSecondary,
                            ),
                          ),
                          Text(
                            'Terakhir update $lastUpdateTime',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textMuted,
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 12),

                      if (visibleOrders.isEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            vertical: 42,
                            horizontal: 20,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: const Color(0xFFF1E8DF)),
                          ),
                          child: Column(
                            children: [
                              Container(
                                width: 56,
                                height: 56,
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFAF6F0),
                                  borderRadius: BorderRadius.circular(18),
                                ),
                                child: const Icon(
                                  Icons.receipt_long_outlined,
                                  size: 28,
                                  color: AppColors.textMuted,
                                ),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                'Belum ada transaksi ditemukan',
                                textAlign: TextAlign.center,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w800,
                                  color: const Color(0xFF4A2E21),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Coba ubah rentang periode atau kata kunci pencarian.',
                                textAlign: TextAlign.center,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 12,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        )
                      else ...[
                        ..._buildResponsiveOrderRows(
                          visibleOrders,
                          timeFormat,
                          columns,
                        ),
                        const SizedBox(height: 4),
                        Semantics(
                          button: true,
                          label: hasMore
                              ? 'Muat Lebih Banyak (${orders.length - visibleOrders.length} lagi)'
                              : 'Muat Lebih Banyak',
                          child: Material(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(18),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(18),
                              onTap: onLoadMore,
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  minHeight: 48,
                                ),
                                child: Container(
                                  width: double.infinity,
                                  alignment: Alignment.center,
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 15,
                                    horizontal: 16,
                                  ),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(18),
                                    border: Border.all(
                                      color: const Color(0xFFEFE5DB),
                                    ),
                                    boxShadow: const [
                                      BoxShadow(
                                        color: Color(0x0A38220F),
                                        blurRadius: 12,
                                        offset: Offset(0, 4),
                                      ),
                                    ],
                                  ),
                                  child: Text(
                                    hasMore
                                        ? 'Muat Lebih Banyak (${orders.length - visibleOrders.length} lagi)'
                                        : 'Muat Lebih Banyak',
                                    textAlign: TextAlign.center,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                      color: const Color(0xFF4A2E21),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildKpiCard({
    required IconData icon,
    required Color iconBg,
    required Color iconColor,
    required String label,
    required String value,
    required Color valueColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFF1E8DF)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A38220F),
            blurRadius: 14,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: iconBg,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icon, color: iconColor, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    value,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 21,
                      fontWeight: FontWeight.w800,
                      color: valueColor,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTransactionCard(OrderModel order, DateFormat timeFormat) {
    final isCancelled = order.isCancelled;
    final isQris = order.isQrisOrDigitalPayment;
    final status = _statusMeta(order);

    final Color iconBg = isCancelled
        ? const Color(0xFFFEF2F2)
        : (isQris ? const Color(0xFFF5F3FF) : const Color(0xFFEFF6FF));
    final Color iconColor = isCancelled
        ? const Color(0xFFDC2626)
        : (isQris ? const Color(0xFF7C3AED) : const Color(0xFF2563EB));
    final IconData paymentIcon =
        isQris ? Icons.qr_code_2_rounded : Icons.payments_rounded;

    final int totalItemQty = order.items.fold(0, (s, i) => s + i.quantity);
    final String cashierLabel =
        (order.cashierName != null && order.cashierName!.trim().isNotEmpty)
            ? order.cashierName!.trim()
            : 'Kasir';

    final String footerText;
    if (isCancelled && order.notes != null && order.notes!.trim().isNotEmpty) {
      footerText = '${order.notes!.trim()} • Kasir: $cashierLabel';
    } else {
      final unit = totalItemQty == 1 ? 'Item' : 'Items';
      footerText = '$totalItemQty $unit • Kasir: $cashierLabel';
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => onOrderTap(order),
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 15, 16, 13),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0xFFF1E8DF)),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x0A38220F),
                  blurRadius: 14,
                  offset: Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: iconBg,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(paymentIcon, color: iconColor, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _formatInvoiceTitle(order.invoiceNumber),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w800,
                              color: const Color(0xFF2B1B12),
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${timeFormat.format(order.createdAt)} • ${order.paymentMethodLabel}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      flex: 0,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 144),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              CurrencyFormatter.format(order.totalAmount),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: isCancelled
                                    ? const Color(0xFF7D695E)
                                    : const Color(0xFF2B1B12),
                                decoration: isCancelled
                                    ? TextDecoration.lineThrough
                                    : TextDecoration.none,
                                decorationColor: const Color(0xFF7D695E),
                              ),
                            ),
                            const SizedBox(height: 5),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: status.bg,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (status.icon != null) ...[
                                    Icon(
                                      status.icon,
                                      size: 11,
                                      color: status.fg,
                                    ),
                                    const SizedBox(width: 3),
                                  ],
                                  Flexible(
                                    child: Text(
                                      status.label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 0.3,
                                        color: status.fg,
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
                  ],
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 11),
                  child: Divider(
                    height: 1,
                    thickness: 1,
                    color: Color(0xFFF3EBE3),
                  ),
                ),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        footerText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Detail',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF4A2E21),
                          ),
                        ),
                        const SizedBox(width: 2),
                        const Icon(
                          Icons.chevron_right_rounded,
                          size: 17,
                          color: Color(0xFF4A2E21),
                        ),
                      ],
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
