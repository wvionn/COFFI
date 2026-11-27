import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/order_status.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../models/order_model.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/order_provider.dart';

class CustomerOrdersTab extends StatefulWidget {
  final VoidCallback onGoToMenu;

  const CustomerOrdersTab({super.key, required this.onGoToMenu});

  @override
  State<CustomerOrdersTab> createState() => _CustomerOrdersTabState();
}

class _CustomerOrdersTabState extends State<CustomerOrdersTab> {
  String? _triggeredSyncForUserId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _ensureSyncedForUser());
  }

  Future<void> _ensureSyncedForUser() async {
    if (!mounted) return;
    final auth = context.read<AuthProvider>();
    final orderProvider = context.read<OrderProvider>();
    final profile = auth.currentProfile;
    final uid = profile?.id;
    if (uid != null &&
        uid.isNotEmpty &&
        _triggeredSyncForUserId != uid &&
        orderProvider.lastSyncedProfileId != uid) {
      _triggeredSyncForUserId = uid;
      await orderProvider.refreshOrders(
        customerId: uid,
        customerName: profile?.fullName,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final orderProvider = context.watch<OrderProvider>();
    final auth = context.watch<AuthProvider>();
    final profile = auth.currentProfile;

    final customerOrders = orderProvider.getCustomerOrders(
      customerId: profile?.id,
      customerName: profile?.fullName,
      customerEmail: profile?.email,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Status & Riwayat Pesanan',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 24,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.4,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              if (orderProvider.isLoading)
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: AppColors.figmaCoffee,
                  ),
                )
              else
                IconButton(
                  tooltip: 'Muat ulang pesanan',
                  constraints: const BoxConstraints(
                    minWidth: 36,
                    minHeight: 36,
                  ),
                  padding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(
                    Icons.refresh_rounded,
                    color: AppColors.figmaCoffee,
                    size: 22,
                  ),
                  onPressed: () => orderProvider.refreshOrders(
                    customerId: profile?.id,
                    customerName: profile?.fullName,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        Expanded(
          child: RefreshIndicator(
            color: AppColors.figmaCoffee,
            onRefresh: () => orderProvider.refreshOrders(
              customerId: profile?.id,
              customerName: profile?.fullName,
            ),
            child: customerOrders.isEmpty
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(
                      parent: BouncingScrollPhysics(),
                    ),
                    padding: const EdgeInsets.fromLTRB(20, 48, 20, 110),
                    children: [
                      Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(22),
                            decoration: BoxDecoration(
                              color: AppColors.figmaSoftCream,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.receipt_long_rounded,
                              size: 46,
                              color: AppColors.figmaHazelnut,
                            ),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            'Belum Ada Pesanan',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Pesan kopi atau pastry favoritmu sekarang!',
                            textAlign: TextAlign.center,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 13,
                              color: AppColors.textMuted,
                            ),
                          ),
                          const SizedBox(height: 20),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.figmaCoffee,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 22,
                                vertical: 12,
                              ),
                            ),
                            onPressed: widget.onGoToMenu,
                            icon: const Icon(Icons.coffee_rounded, size: 18),
                            label: Text(
                              'Eksplor Menu',
                              style: GoogleFonts.plusJakartaSans(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  )
                : ListView.builder(
                    physics: const AlwaysScrollableScrollPhysics(
                      parent: BouncingScrollPhysics(),
                    ),
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 110),
                    itemCount: customerOrders.length,
                    itemBuilder: (ctx, index) {
                      final order = customerOrders[index];
                      return _buildOrderCard(context, order);
                    },
                  ),
          ),
        ),
      ],
    );
  }

  Widget _buildOrderCard(BuildContext context, OrderModel order) {
    final statusBadge = _resolveStatusBadge(order);
    final badgeColor = statusBadge.color;
    final badgeText = statusBadge.label;
    final badgeIcon = statusBadge.icon;

    final timeStr = DateFormat('dd MMM yyyy, HH:mm').format(order.createdAt);

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFEADBCE), width: 1.2),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF38220F).withOpacity(0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Order Header
          Row(
            children: [
              Expanded(
                child: Text(
                  order.invoiceNumber,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: badgeColor.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(badgeIcon, size: 13, color: badgeColor),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          badgeText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: badgeColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Antrean ${order.displayQueueNumber} • ${order.orderTypeLabel}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.figmaCoffee,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                timeStr,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 11.5,
                  color: AppColors.textMuted,
                ),
              ),
            ],
          ),

          if (order.isReady) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFCCFBF1),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFF0D9488), width: 1.4),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0D9488),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      order.displayQueueNumber,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Nomor Antrean ${order.displayQueueNumber} — Silakan ambil pesanan di counter',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: const Color(0xFF115E59),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          const Divider(height: 20, color: Color(0xFFF0E7DD)),

          // Items summary
          ...order.items.map((item) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${item.quantity}x ${item.productName}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    CurrencyFormatter.formatRupiah(item.subtotal),
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            );
          }),

          if (order.taxAmount > 0) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: Text(
                    order.effectiveTaxLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textMuted,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  CurrencyFormatter.formatRupiah(order.taxAmount),
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ],

          const SizedBox(height: 10),

          // Total
          Row(
            children: [
              Expanded(
                child: Text(
                  'Total Pembayaran',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                CurrencyFormatter.formatRupiah(order.totalAmount),
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 15,
                  fontWeight: FontWeight.w900,
                  color: AppColors.figmaCoffee,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  _OrderStatusBadge _resolveStatusBadge(OrderModel order) {
    final normalized = OrderStatuses.normalize(order.status);
    switch (normalized) {
      case OrderStatuses.waitingValidation:
      case OrderStatuses.pending:
        return const _OrderStatusBadge(
          label: 'Menunggu Validasi',
          color: AppColors.amberOrange,
          icon: Icons.schedule,
        );
      case OrderStatuses.processing:
        return const _OrderStatusBadge(
          label: 'Diproses Dapur',
          color: AppColors.coldBrewBlue,
          icon: Icons.soup_kitchen_outlined,
        );
      case OrderStatuses.ready:
        return const _OrderStatusBadge(
          label: 'Siap Disajikan',
          color: Color(0xFF0D9488),
          icon: Icons.notifications_active_outlined,
        );
      case OrderStatuses.delivering:
        return const _OrderStatusBadge(
          label: 'Sedang Diantar',
          color: AppColors.coldBrewBlue,
          icon: Icons.delivery_dining_outlined,
        );
      case OrderStatuses.completed:
        return const _OrderStatusBadge(
          label: 'Selesai',
          color: AppColors.matchaGreen,
          icon: Icons.check_circle_outline,
        );
      case OrderStatuses.cancelled:
        return const _OrderStatusBadge(
          label: 'Dibatalkan',
          color: AppColors.berryRed,
          icon: Icons.cancel_outlined,
        );
      default:
        final fallbackText = order.status.trim().isEmpty
            ? 'Status Tidak Diketahui'
            : order.status.trim();
        return _OrderStatusBadge(
          label: fallbackText,
          color: const Color(0xFF6B7280),
          icon: Icons.help_outline_rounded,
        );
    }
  }
}

class _OrderStatusBadge {
  final String label;
  final Color color;
  final IconData icon;

  const _OrderStatusBadge({
    required this.label,
    required this.color,
    required this.icon,
  });
}
