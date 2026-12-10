import 'dart:async';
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
import '../../../services/midtrans_payment_service.dart';
import '../../../services/supabase_service.dart';
import '../widgets/customer_payment_sheet.dart';
import '../widgets/customer_receipt_dialog.dart';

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

    final timeStr = _formatOrderDate(order.createdAt);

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

          if (!order.isCancelled &&
              (!order.isPaymentPaid || order.isWaitingValidation)) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: order.isPaymentPaid
                    ? const Color(0xFFECFDF5)
                    : const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: order.isPaymentPaid
                      ? const Color(0xFFA7F3D0)
                      : const Color(0xFFFDE68A),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    order.isPaymentPaid
                        ? Icons.verified_user_rounded
                        : (order.isCashPayment
                              ? Icons.payments_outlined
                              : Icons.qr_code_2_rounded),
                    size: 17,
                    color: order.isPaymentPaid
                        ? const Color(0xFF065F46)
                        : const Color(0xFF92400E),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      order.isPaymentPaid
                          ? 'Pembayaran sudah lunas. Pesanan diteruskan ke antrean dapur.'
                          : (order.isCashPayment
                                ? 'Silakan bayar tunai di kasir dengan nomor antrean ${order.displayQueueNumber} agar pesanan langsung diproses dapur.'
                                : 'Selesaikan pembayaran QRIS / Virtual Account agar pesanan otomatis masuk dapur dan E-Receipt aktif.'),
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11.5,
                        height: 1.4,
                        fontWeight: FontWeight.w700,
                        color: order.isPaymentPaid
                            ? const Color(0xFF065F46)
                            : const Color(0xFF92400E),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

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
                      'Nomor Antrean ${order.displayQueueNumber} - Silakan ambil pesanan di counter',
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

          // Payment / E-Receipt Actions (E-Receipt hidden completely until payment_status == 'paid')
          ...() {
            final showPayNowButton =
                !order.isCancelled &&
                order.isQrisOrDigitalPayment &&
                !order.isPaymentPaid;
            final showEReceiptButton =
                !order.isCancelled && order.isPaymentPaid;

            if (!showPayNowButton && !showEReceiptButton) {
              return const <Widget>[];
            }

            return <Widget>[
              const SizedBox(height: 12),
              Row(
                children: [
                  if (showPayNowButton)
                    Expanded(
                      child: SizedBox(
                        height: 44,
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.figmaCoffee,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: () =>
                              _handleResumeMidtransPayment(context, order),
                          icon: const Icon(Icons.qr_code_2_rounded, size: 17),
                          label: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              'Bayar Sekarang',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (showEReceiptButton)
                    Expanded(
                      child: SizedBox(
                        height: 44,
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.figmaCoffee,
                            side: const BorderSide(color: Color(0xFFD6C2B2)),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: () => _handleOpenReceipt(context, order),
                          icon: const Icon(
                            Icons.receipt_long_rounded,
                            size: 17,
                          ),
                          label: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              'Lihat E-Receipt',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ];
          }(),
        ],
      ),
    );
  }

  Future<void> _handleOpenReceipt(
    BuildContext context,
    OrderModel order,
  ) async {
    final auth = context.read<AuthProvider>();
    final payRow = await MidtransPaymentService.instance.fetchPaymentRow(
      order.id,
    );
    if (!context.mounted) return;

    final livePayStatus =
        payRow?['payment_status']?.toString().trim().toLowerCase() ?? '';
    final isPaid = payRow != null
        ? livePayStatus == 'paid'
        : order.isPaymentPaid;

    if (!isPaid || order.isCancelled) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'E-Receipt hanya dapat dibuka setelah pembayaran berstatus LUNAS.',
          ),
          backgroundColor: AppColors.amberOrange,
        ),
      );
      return;
    }

    final email = order.customerEmail ?? auth.currentProfile?.email;
    final ref =
        payRow?['midtrans_order_id']?.toString() ??
        payRow?['reference_number']?.toString() ??
        order.effectivePaymentReference;
    final alreadyEmailed = payRow?['invoice_emailed_at'] != null;

    await CustomerReceiptDialog.show(
      context,
      order: order.copyWith(paymentStatus: 'paid'),
      isPaid: true,
      customerEmail: email,
      referenceNumber: ref,
      initialEmailSent: alreadyEmailed,
    );
  }

  Future<void> _handleResumeMidtransPayment(
    BuildContext context,
    OrderModel order,
  ) async {
    final sb = SupabaseService.instance;
    if (!sb.isConnected && !(await sb.ensureConnected())) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Koneksi Supabase tidak tersedia. Pastikan perangkat terhubung ke internet.',
          ),
          backgroundColor: AppColors.berryRed,
        ),
      );
      return;
    }
    if (!context.mounted) return;

    final payRow = await MidtransPaymentService.instance.fetchPaymentRow(
      order.id,
    );
    if (!context.mounted) return;

    if (payRow != null &&
        payRow['payment_status']?.toString().toLowerCase() == 'paid') {
      await _handleOpenReceipt(context, order.copyWith(paymentStatus: 'paid'));
      if (mounted) {
        context.read<OrderProvider>().refreshOrders();
      }
      return;
    }

    final existingQr = payRow?['qr_string']?.toString();
    final existingQrUrl = payRow?['qr_url']?.toString();
    final existingVa = payRow?['va_number']?.toString();
    final existingMidtransId =
        payRow?['midtrans_order_id']?.toString() ??
        payRow?['reference_number']?.toString();
    final expiresAt = payRow?['expires_at'] != null
        ? DateTime.tryParse(payRow!['expires_at'].toString())?.toLocal()
        : null;
    final notExpired =
        expiresAt == null ||
        expiresAt.isAfter(DateTime.now().add(const Duration(seconds: 30)));

    MidtransChargeResult charge;
    if (notExpired &&
        ((existingQr != null && existingQr.isNotEmpty) ||
            (existingQrUrl != null && existingQrUrl.isNotEmpty) ||
            (existingVa != null && existingVa.isNotEmpty))) {
      final sandboxScanUrl = await MidtransPaymentService.instance
          .getSandboxScanUrl(order.id);
      if (!context.mounted) return;
      charge = MidtransChargeResult(
        success: true,
        orderId: order.id,
        midtransOrderId: existingMidtransId,
        paymentType: order.resolvedPaymentMethod,
        grossAmount: order.totalAmount,
        qrString: existingQr,
        qrUrl: existingQrUrl,
        vaNumber: existingVa,
        bankName: payRow?['bank_name']?.toString(),
        expiresAt: expiresAt,
        isSandbox:
            sandboxScanUrl != null ||
            (existingQrUrl?.contains('sandbox') ?? true),
        sandboxScanUrl: sandboxScanUrl,
        simulatorUrl: order.resolvedPaymentMethod == 'transfer'
            ? 'https://simulator.sandbox.midtrans.com/'
            : 'https://simulator.sandbox.midtrans.com/v2/qris/index',
      );
    } else {
      final auth = context.read<AuthProvider>();
      try {
        await sb.ensureOrderSynced(order);
      } on TimeoutException {
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Koneksi ke server timeout. Pastikan internet aktif lalu coba lagi.',
            ),
            backgroundColor: AppColors.berryRed,
          ),
        );
        return;
      } on StateError catch (e) {
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.message),
            backgroundColor: AppColors.berryRed,
          ),
        );
        return;
      } catch (e) {
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal menyinkronkan pesanan: $e'),
            backgroundColor: AppColors.berryRed,
          ),
        );
        return;
      }

      if (!context.mounted) return;
      charge = await MidtransPaymentService.instance.createCharge(
        order: order,
        paymentType: order.resolvedPaymentMethod,
        customerEmail: order.customerEmail ?? auth.currentProfile?.email,
      );
      if (!context.mounted) return;
      if (!charge.success) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(charge.errorMessage ?? 'Gagal memuat QRIS Midtrans.'),
            backgroundColor: AppColors.berryRed,
          ),
        );
        return;
      }
      if (charge.transactionStatus.toLowerCase() == 'settlement') {
        await _handleOpenReceipt(
          context,
          order.copyWith(paymentStatus: 'paid'),
        );
        if (mounted) {
          context.read<OrderProvider>().refreshOrders();
        }
        return;
      }
    }

    await CustomerPaymentSheet.show(
      context,
      onOrderSuccess: () {
        if (!mounted) return;
        context.read<OrderProvider>().refreshOrders();
      },
      existingOrder: order,
      existingCharge: charge,
    );
  }

  String _formatOrderDate(DateTime dt) {
    try {
      return DateFormat('dd MMM yyyy, HH:mm', 'id_ID').format(dt.toLocal());
    } catch (_) {
      return DateFormat('dd MMM yyyy, HH:mm').format(dt.toLocal());
    }
  }

  _OrderStatusBadge _resolveStatusBadge(OrderModel order) {
    final normalized = OrderStatuses.normalize(order.status);

    if (normalized == OrderStatuses.cancelled) {
      return const _OrderStatusBadge(
        label: 'Dibatalkan',
        color: AppColors.berryRed,
        icon: Icons.cancel_outlined,
      );
    }

    if (!order.isPaymentPaid) {
      if (order.isCashPayment) {
        return const _OrderStatusBadge(
          label: 'Menunggu Bayar di Kasir',
          color: Color(0xFF9A3412),
          icon: Icons.payments_outlined,
        );
      }
      return const _OrderStatusBadge(
        label: 'Menunggu Pembayaran QRIS',
        color: Color(0xFF9A3412),
        icon: Icons.qr_code_2_rounded,
      );
    }

    switch (normalized) {
      case OrderStatuses.waitingValidation:
      case OrderStatuses.pending:
      case OrderStatuses.processing:
        return _OrderStatusBadge(
          label: 'Diproses',
          color: normalized == OrderStatuses.processing
              ? AppColors.coldBrewBlue
              : AppColors.figmaCoffee,
          icon: normalized == OrderStatuses.processing
              ? Icons.soup_kitchen_outlined
              : Icons.receipt_long_rounded,
        );
      case OrderStatuses.ready:
        return _OrderStatusBadge(
          label: order.isDelivery ? 'Siap Diantar' : 'Siap Diambil',
          color: const Color(0xFF0F766E),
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
          color: Color(0xFF166534),
          icon: Icons.check_circle_outline,
        );
      default:
        final fallbackText = order.status.trim().isEmpty
            ? 'Status Tidak Diketahui'
            : order.status.trim();
        return _OrderStatusBadge(
          label: fallbackText,
          color: const Color(0xFF4B5563),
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
