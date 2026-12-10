import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/order_status.dart';
import '../../core/utils/currency_formatter.dart';
import '../../models/order_model.dart';
import '../../providers/order_provider.dart';
import '../../services/midtrans_payment_service.dart';
import '../../services/supabase_service.dart';

class KasirOrdersTrackingScreen extends StatefulWidget {
  const KasirOrdersTrackingScreen({super.key});

  @override
  State<KasirOrdersTrackingScreen> createState() =>
      _KasirOrdersTrackingScreenState();
}

class _KasirOrdersTrackingScreenState extends State<KasirOrdersTrackingScreen> {
  String _selectedFilter =
      'Semua'; // 'Semua', 'Perlu Validasi', 'Sedang Diracik', 'Siap Ambil'
  final Set<String> _updatingOrderIds = {};
  final Set<String> _checkingMidtransIds = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        context.read<OrderProvider>().refreshOrders();
      }
    });
  }

  String _formatCustomerDisplayName(String? rawName) {
    final cleaned = (rawName ?? '')
        .replaceFirst(RegExp(r'^kak\s+', caseSensitive: false), '')
        .trim();
    return cleaned.isNotEmpty ? cleaned : 'Pelanggan';
  }

  Future<void> _confirmAndRejectOrder(
    OrderProvider orderProvider,
    OrderModel order,
  ) async {
    if (_updatingOrderIds.contains(order.id)) return;
    final customerLabel = _formatCustomerDisplayName(order.customerName);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: const BoxDecoration(
                color: Color(0xFFFEE2E2),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.warning_amber_rounded,
                color: AppColors.berryRed,
                size: 22,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Tolak Pesanan ${order.displayQueueNumber}?',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: AppColors.espressoDark,
                ),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Pesanan atas nama Kak $customerLabel (${order.invoiceNumber}) sebesar ${CurrencyFormatter.format(order.totalAmount)} akan dibatalkan.',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 13,
                height: 1.45,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFFECACA)),
              ),
              child: Text(
                'Pastikan pelanggan sudah diberitahu sebelum menolak pesanan.',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF991B1B),
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, false),
            child: Text(
              'Batal',
              style: GoogleFonts.plusJakartaSans(
                fontWeight: FontWeight.w700,
                color: AppColors.textSecondary,
              ),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.berryRed,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: () => Navigator.pop(dialogCtx, true),
            child: Text(
              'Ya, Tolak Pesanan',
              style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      await _handleStatusUpdate(
        orderProvider,
        order,
        OrderStatuses.cancelled,
        'Pesanan Kak $customerLabel telah ditolak & dibatalkan.',
        AppColors.berryRed,
      );
    }
  }

  Future<void> _checkMidtransStatus(
    OrderProvider orderProvider,
    OrderModel order,
  ) async {
    if (_checkingMidtransIds.contains(order.id)) return;
    setState(() => _checkingMidtransIds.add(order.id));
    try {
      String? midtransOrderId = order.effectivePaymentReference;
      if (midtransOrderId == null || midtransOrderId.isEmpty) {
        final payRow = await MidtransPaymentService.instance.fetchPaymentRow(
          order.id,
        );
        midtransOrderId =
            payRow?['midtrans_order_id']?.toString() ??
            payRow?['reference_number']?.toString();
        final dbStatus =
            payRow?['payment_status']?.toString().toLowerCase() ?? '';
        if (dbStatus == 'paid') {
          await orderProvider.refreshOrders();
          if (!mounted) return;
          final refreshed = orderProvider.orders
              .where((o) => o.id == order.id)
              .firstOrNull;
          final stillWaiting = refreshed?.isWaitingValidation ?? false;
          ScaffoldMessenger.of(context)
            ..clearSnackBars()
            ..showSnackBar(
              SnackBar(
                content: Text(
                  stillWaiting
                      ? 'Pembayaran sudah tercatat LUNAS. Klik Validasi & Masuk Dapur untuk meneruskan pesanan.'
                      : 'Pembayaran sudah tercatat LUNAS dan pesanan otomatis masuk antrean Dapur.',
                ),
                backgroundColor: AppColors.matchaGreen,
              ),
            );
          return;
        }
      }

      if (midtransOrderId == null || midtransOrderId.isEmpty) {
        await orderProvider.refreshOrders();
        if (!mounted) return;
        ScaffoldMessenger.of(context)
          ..clearSnackBars()
          ..showSnackBar(
            const SnackBar(
              content: Text(
                'Belum ada ID transaksi Midtrans untuk pesanan ini. Pembeli mungkin belum membuka QRIS/VA.',
              ),
              backgroundColor: AppColors.amberOrange,
            ),
          );
        return;
      }

      final result = await MidtransPaymentService.instance.checkStatus(
        orderId: order.id,
        midtransOrderId: midtransOrderId,
        customerEmail: order.customerEmail,
      );
      await orderProvider.refreshOrders();
      if (!mounted) return;

      if (result.errorMessage != null && result.errorMessage!.isNotEmpty) {
        ScaffoldMessenger.of(context)
          ..clearSnackBars()
          ..showSnackBar(
            SnackBar(
              content: Text(result.errorMessage!),
              backgroundColor: AppColors.berryRed,
            ),
          );
      } else if (result.isPaid) {
        final refreshed = orderProvider.orders
            .where((o) => o.id == order.id)
            .firstOrNull;
        final stillWaiting = refreshed?.isWaitingValidation ?? false;
        ScaffoldMessenger.of(context)
          ..clearSnackBars()
          ..showSnackBar(
            SnackBar(
              content: Text(
                stillWaiting
                    ? 'TERVERIFIKASI LUNAS di Midtrans! Klik Validasi & Masuk Dapur.'
                    : 'TERVERIFIKASI LUNAS di Midtrans! Pesanan otomatis masuk antrean Dapur.',
              ),
              backgroundColor: AppColors.matchaGreen,
              duration: const Duration(seconds: 4),
            ),
          );
      } else if (result.isFailed) {
        ScaffoldMessenger.of(context)
          ..clearSnackBars()
          ..showSnackBar(
            const SnackBar(
              content: Text(
                'Transaksi Midtrans GAGAL atau KEDALUWARSA. Pesanan otomatis dibatalkan.',
              ),
              backgroundColor: AppColors.berryRed,
            ),
          );
      } else {
        ScaffoldMessenger.of(context)
          ..clearSnackBars()
          ..showSnackBar(
            SnackBar(
              content: Text(
                'Status Midtrans masih ${result.transactionStatus.toUpperCase()}. Dana belum masuk dari pelanggan.',
              ),
              backgroundColor: const Color(0xFFB45309),
              duration: const Duration(seconds: 4),
            ),
          );
      }
    } finally {
      if (mounted) {
        setState(() => _checkingMidtransIds.remove(order.id));
      }
    }
  }

  Future<void> _confirmAndValidateOrder(
    OrderProvider orderProvider,
    OrderModel order,
  ) async {
    if (_updatingOrderIds.contains(order.id)) return;
    final customerLabel = _formatCustomerDisplayName(order.customerName);
    final isVerifiedPaid = order.isPaymentPaid;
    final isCash = order.isCashPayment;
    final isUnpaidDigital = !isCash && !isVerifiedPaid;

    final action = await showDialog<String>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: isUnpaidDigital
                    ? const Color(0xFFFEE2E2)
                    : (isVerifiedPaid
                          ? const Color(0xFFDCFCE7)
                          : const Color(0xFFFEF3C7)),
                shape: BoxShape.circle,
              ),
              child: Icon(
                isUnpaidDigital
                    ? Icons.gpp_maybe_rounded
                    : (isVerifiedPaid
                          ? Icons.verified_rounded
                          : Icons.payments_rounded),
                color: isUnpaidDigital
                    ? AppColors.berryRed
                    : (isVerifiedPaid
                          ? AppColors.matchaGreen
                          : const Color(0xFFB45309)),
                size: 22,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                isUnpaidDigital
                    ? 'Validasi Manual Darurat'
                    : (isCash
                          ? 'Konfirmasi Terima Tunai'
                          : 'Validasi Pesanan ${order.displayQueueNumber}'),
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.espressoDark,
                ),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFFAF6F2),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFEADBCE)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildDialogMetaRow('Pemesan', 'Kak $customerLabel'),
                  _buildDialogMetaRow('Invoice', order.invoiceNumber),
                  _buildDialogMetaRow('Metode', order.paymentMethodLabel),
                  _buildDialogMetaRow(
                    'Total',
                    CurrencyFormatter.format(order.totalAmount),
                  ),
                  if (order.effectivePaymentReference != null)
                    _buildDialogMetaRow(
                      'Ref Midtrans',
                      order.effectivePaymentReference!,
                    ),
                  _buildDialogMetaRow(
                    'Status Bayar',
                    isVerifiedPaid ? 'TERVERIFIKASI LUNAS' : 'PENDING',
                    valueColor: isVerifiedPaid
                        ? AppColors.matchaGreen
                        : AppColors.berryRed,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (isUnpaidDigital)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFFECACA)),
                ),
                child: Text(
                  'Webhook Midtrans masih mencatat status PENDING. Cek status Midtrans terlebih dahulu atau pastikan dana benar-benar masuk sebelum validasi manual darurat agar terhindar dari bukti bayar palsu.',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12,
                    height: 1.45,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF991B1B),
                  ),
                ),
              )
            else if (isCash)
              Text(
                'Pastikan uang tunai sebesar ${CurrencyFormatter.format(order.totalAmount)} sudah diterima dari Kak $customerLabel. Setelah dikonfirmasi, pesanan masuk antrean dapur dan invoice LUNAS dikirim ke pelanggan.',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12.5,
                  height: 1.45,
                  color: AppColors.textSecondary,
                ),
              )
            else
              Text(
                'Pembayaran digital telah tercatat lunas. Teruskan pesanan ke antrean dapur dan kirim invoice LUNAS jika belum terkirim.',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12.5,
                  height: 1.45,
                  color: AppColors.textSecondary,
                ),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, 'cancel'),
            child: Text(
              'Batal',
              style: GoogleFonts.plusJakartaSans(
                fontWeight: FontWeight.w700,
                color: AppColors.textSecondary,
              ),
            ),
          ),
          if (isUnpaidDigital)
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.espressoDark,
                side: const BorderSide(color: AppColors.roastedCoffee),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: () => Navigator.pop(dialogCtx, 'check_midtrans'),
              child: Text(
                'Cek Midtrans',
                style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w800),
              ),
            ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: isUnpaidDigital
                  ? const Color(0xFFB45309)
                  : AppColors.matchaGreen,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: () => Navigator.pop(dialogCtx, 'approve'),
            child: Text(
              isUnpaidDigital
                  ? 'Tetap Validasi Manual'
                  : (isCash ? 'Uang Diterima & Proses' : 'Validasi & Proses'),
              style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );

    if (!mounted) return;
    if (action == 'check_midtrans') {
      await _checkMidtransStatus(orderProvider, order);
      return;
    }
    if (action == 'approve') {
      final ok = await _handleStatusUpdate(
        orderProvider,
        order,
        OrderStatuses.pending,
        isCash
            ? 'Tunai dari Kak $customerLabel diterima! Pesanan masuk antrean dapur.'
            : 'Pembayaran Kak $customerLabel tervalidasi! Pesanan masuk antrean dapur.',
        AppColors.matchaGreen,
      );
      if (ok) {
        orderProvider.markOrderValidatedLocally(order.id);
        unawaited(_dispatchInvoiceIfNeeded(order));
      }
    }
  }

  Future<void> _dispatchInvoiceIfNeeded(OrderModel order) async {
    final sb = SupabaseService.instance;
    final paidAt = order.paidAt ?? DateTime.now();

    if (sb.isConnected) {
      final payRow = await MidtransPaymentService.instance.fetchPaymentRow(
        order.id,
      );
      final currentPayStatus =
          payRow?['payment_status']?.toString().toLowerCase() ?? '';
      if (payRow != null && currentPayStatus != 'paid') {
        try {
          await sb.client
              .from('payments')
              .update({
                'payment_status': 'paid',
                'paid_at': paidAt.toUtc().toIso8601String(),
              })
              .eq('order_id', order.id);
        } catch (e) {
          debugPrint(
            'Kasir _dispatchInvoiceIfNeeded payment_status sync (${order.id}): $e',
          );
        }
      }
      if (payRow?['invoice_emailed_at'] != null) return;
    }

    var email = (order.customerEmail ?? '').trim();
    if ((!email.contains('@') || email.toLowerCase().endsWith('@coffi.com')) &&
        sb.isConnected &&
        (order.customerId ?? '').trim().isNotEmpty) {
      try {
        final prof = await sb.client
            .from('profiles')
            .select('email')
            .eq('id', order.customerId!)
            .maybeSingle();
        final profEmail = prof?['email']?.toString().trim() ?? '';
        if (profEmail.contains('@') &&
            !profEmail.toLowerCase().endsWith('@coffi.com')) {
          email = profEmail;
        }
      } catch (e) {
        debugPrint('Kasir profile email lookup (${order.id}): $e');
      }
    }

    if (!email.contains('@') || email.toLowerCase().endsWith('@coffi.com')) {
      return;
    }

    await MidtransPaymentService.instance.sendInvoiceEmail(
      order: order.copyWith(
        status: OrderStatuses.pending,
        paymentStatus: 'paid',
        paidAt: paidAt,
      ),
      toEmail: email,
      paymentStatus: 'paid',
    );
  }

  Widget _buildDialogMetaRow(
    String label,
    String value, {
    Color? valueColor,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 92,
            child: Text(
              label,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12,
                color: AppColors.textMuted,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: valueColor ?? AppColors.espressoDark,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPaymentVerificationPanel(
    OrderProvider orderProvider,
    OrderModel order, {
    required bool isUpdating,
  }) {
    final isVerifiedPaid = order.isPaymentPaid;
    final isCash = order.isCashPayment;
    final isChecking = _checkingMidtransIds.contains(order.id);
    final ref = order.effectivePaymentReference;
    final paidTimeText = order.paidAt != null
        ? DateFormat('HH:mm').format(order.paidAt!.toLocal())
        : null;

    final Color bgColor = isVerifiedPaid
        ? const Color(0xFFECFDF5)
        : (isCash ? const Color(0xFFFFFBEB) : const Color(0xFFFEF2F2));
    final Color borderColor = isVerifiedPaid
        ? const Color(0xFFA7F3D0)
        : (isCash ? const Color(0xFFFDE68A) : const Color(0xFFFECACA));
    final Color accentColor = isVerifiedPaid
        ? const Color(0xFF065F46)
        : (isCash ? const Color(0xFF92400E) : const Color(0xFF991B1B));
    final IconData icon = isVerifiedPaid
        ? Icons.verified_rounded
        : (isCash ? Icons.payments_outlined : Icons.gpp_maybe_rounded);
    final String title = isVerifiedPaid
        ? 'Pembayaran Terverifikasi Lunas'
        : (isCash
              ? 'Bayar Tunai di Kasir (Belum Diterima)'
              : 'Menunggu Midtrans (Validasi Manual Darurat)');
    final String subtitle = isVerifiedPaid
        ? 'Dana ${order.paymentMethodLabel} sudah tercatat masuk${paidTimeText != null ? ' pukul $paidTimeText WIB' : ''}. Siap diteruskan ke dapur.'
        : (isCash
              ? 'Pastikan pelanggan menyerahkan uang tunai ${CurrencyFormatter.format(order.totalAmount)} sebelum konfirmasi agar masuk dapur & invoice LUNAS terkirim.'
              : 'Webhook Midtrans belum masuk. Cek status Midtrans terlebih dahulu; gunakan Validasi Manual hanya jika dana sudah dipastikan masuk.');

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor, width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: accentColor),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  title,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: accentColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            subtitle,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 11.5,
              height: 1.4,
              fontWeight: FontWeight.w600,
              color: accentColor,
            ),
          ),
          if (ref != null && ref.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'ID Transaksi: $ref',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: accentColor,
              ),
            ),
          ],
          if (!isCash && !isVerifiedPaid) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              height: 44,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: accentColor,
                  backgroundColor: Colors.white,
                  side: BorderSide(color: borderColor, width: 1.4),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: (isChecking || isUpdating)
                    ? null
                    : () => _checkMidtransStatus(orderProvider, order),
                icon: isChecking
                    ? SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: accentColor,
                        ),
                      )
                    : const Icon(Icons.sync_rounded, size: 17),
                label: Text(
                  isChecking
                      ? 'Mengecek ke Midtrans...'
                      : 'Cek Status Pembayaran Midtrans',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<bool> _handleStatusUpdate(
    OrderProvider orderProvider,
    OrderModel order,
    String newStatus,
    String successMessage,
    Color snackColor,
  ) async {
    if (_updatingOrderIds.contains(order.id)) return false;
    setState(() => _updatingOrderIds.add(order.id));
    try {
      final ok = await orderProvider.updateStatus(order.id, newStatus);
      if (!mounted) return false;
      if (ok) {
        ScaffoldMessenger.of(context)
          ..clearSnackBars()
          ..showSnackBar(
            SnackBar(
              content: Text(successMessage),
              backgroundColor: snackColor,
            ),
          );
      } else {
        final errorDetail =
            orderProvider.errorMessage ??
            'Gagal memperbarui status pesanan. Coba lagi.';
        debugPrint(
          'KasirOrdersTrackingScreen._handleStatusUpdate gagal '
          '(order.id=${order.id}, invoice=${order.invoiceNumber}, '
          'targetStatus=$newStatus): $errorDetail',
        );
        ScaffoldMessenger.of(context)
          ..clearSnackBars()
          ..showSnackBar(
            SnackBar(
              content: Text(errorDetail),
              backgroundColor: AppColors.berryRed,
              duration: const Duration(seconds: 5),
            ),
          );
      }
      return ok;
    } finally {
      if (mounted) {
        setState(() => _updatingOrderIds.remove(order.id));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final orderProvider = context.watch<OrderProvider>();
    final allOrders = orderProvider.orders
        .where((o) => !o.isCancelled && !o.isCompleted)
        .toList();

    List<OrderModel> displayedOrders;
    if (_selectedFilter == 'Perlu Validasi') {
      displayedOrders = allOrders.where((o) => o.isWaitingValidation).toList();
    } else if (_selectedFilter == 'Sedang Diracik') {
      displayedOrders = allOrders
          .where((o) => o.isProcessing || o.isPending)
          .toList();
    } else if (_selectedFilter == 'Siap Ambil') {
      displayedOrders = allOrders
          .where((o) => o.isReady || o.isDelivering)
          .toList();
    } else {
      displayedOrders = allOrders;
    }

    final waitingCount = orderProvider.waitingValidationOrders.length;

    return Scaffold(
      backgroundColor: AppColors.softSand,
      appBar: AppBar(
        title: Text(
          'LIVE STATUS ANTREAN & VALIDASI',
          style: GoogleFonts.plusJakartaSans(
            fontWeight: FontWeight.w800,
            fontSize: 15,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Muat ulang antrean',
            icon: orderProvider.isLoading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.espressoDark,
                    ),
                  )
                : const Icon(Icons.refresh_rounded),
            onPressed: orderProvider.isLoading
                ? null
                : () => orderProvider.refreshOrders(),
          ),
        ],
      ),
      body: Column(
        children: [
          // Filter Tabs (Scrollable)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            color: Colors.white,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _buildFilterChip('Semua (${allOrders.length})', 'Semua'),
                  const SizedBox(width: 8),
                  _buildFilterChip(
                    '⚡ Perlu Validasi ($waitingCount)',
                    'Perlu Validasi',
                    hasAlert: waitingCount > 0,
                  ),
                  const SizedBox(width: 8),
                  _buildFilterChip(
                    'Sedang Diracik (${orderProvider.newKitchenOrders.length + orderProvider.inProgressKitchenOrders.length})',
                    'Sedang Diracik',
                  ),
                  const SizedBox(width: 8),
                  _buildFilterChip(
                    'Siap Ambil/Antar (${orderProvider.readyKitchenOrders.length + orderProvider.deliveringOrders.length})',
                    'Siap Ambil',
                  ),
                ],
              ),
            ),
          ),

          // Orders List
          Expanded(
            child: RefreshIndicator(
              color: AppColors.roastedCoffee,
              onRefresh: () => orderProvider.refreshOrders(),
              child: displayedOrders.isEmpty
                  ? ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: [
                        SizedBox(
                          height: MediaQuery.of(context).size.height * 0.55,
                          child: Center(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(
                                  Icons.check_circle_outline,
                                  size: 54,
                                  color: AppColors.matchaGreen,
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  'Tidak Ada Antrean Berjalan',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Semua pesanan pelanggan sudah selesai.',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 12,
                                    color: AppColors.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    )
                  : ListView.builder(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.all(16),
                      itemCount: displayedOrders.length,
                      itemBuilder: (context, index) {
                        final order = displayedOrders[index];
                        final isUpdating = _updatingOrderIds.contains(order.id);

                        Color statusColor;
                        String statusText;
                        IconData statusIcon;

                        if (order.isWaitingValidation) {
                          if (order.isPaymentPaid) {
                            statusColor = const Color(0xFF047857);
                            statusText = 'SUDAH BAYAR • PERLU VALIDASI KASIR';
                            statusIcon = Icons.verified_user_rounded;
                          } else if (order.isCashPayment) {
                            statusColor = const Color(0xFFB45309);
                            statusText = 'TUNAI DI KASIR • PERLU VALIDASI';
                            statusIcon = Icons.payments_rounded;
                          } else {
                            statusColor = AppColors.berryRed;
                            statusText = 'BELUM BAYAR • CEK MIDTRANS';
                            statusIcon = Icons.gpp_maybe_rounded;
                          }
                        } else if (order.isDelivering) {
                          statusColor = AppColors.coldBrewBlue;
                          statusText = '🛵 SEDANG DIANTAR KURIR';
                          statusIcon = Icons.delivery_dining;
                        } else if (order.isReady) {
                          statusColor = AppColors.matchaGreen;
                          statusText = order.isDelivery
                              ? '🟢 SIAP DIANTAR'
                              : '🟢 SIAP DIAMBIL';
                          statusIcon = Icons.check_circle_rounded;
                        } else if (order.isProcessing) {
                          statusColor = AppColors.amberOrange;
                          statusText = '🟡 SEDANG DIRACIK BARISTA';
                          statusIcon = Icons.soup_kitchen;
                        } else {
                          statusColor = AppColors.roastedCoffee;
                          statusText = '⚪ MENUNGGU DIRACIK DAPUR';
                          statusIcon = Icons.hourglass_top;
                        }

                        return Container(
                          margin: const EdgeInsets.only(bottom: 14),
                          padding: const EdgeInsets.all(18),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: order.isWaitingValidation
                                  ? AppColors.berryRed
                                  : (order.isReady
                                        ? AppColors.matchaGreen
                                        : const Color(0xFFE5E7EB)),
                              width:
                                  (order.isWaitingValidation || order.isReady)
                                  ? 2
                                  : 1,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: order.isWaitingValidation
                                    ? AppColors.berryRed.withOpacity(0.08)
                                    : (order.isReady
                                          ? AppColors.matchaGreen.withOpacity(
                                              0.12,
                                            )
                                          : Colors.black.withOpacity(0.04)),
                                blurRadius: 10,
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Status Header
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Row(
                                      children: [
                                        Icon(
                                          statusIcon,
                                          color: statusColor,
                                          size: 18,
                                        ),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Text(
                                            statusText,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: GoogleFonts.plusJakartaSans(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w800,
                                              color: statusColor,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppColors.softSand,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      '⏱️ ${order.elapsedMinutes} mnt lalu',
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),

                              // Customer Name, Queue Number & Order Type Badge
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 7,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppColors.figmaCoffee,
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(
                                      order.displayQueueNumber,
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w900,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Atas Nama: Kak ${_formatCustomerDisplayName(order.customerName)}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: GoogleFonts.plusJakartaSans(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w900,
                                            color: AppColors.espressoDark,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Wrap(
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          spacing: 6,
                                          runSpacing: 4,
                                          children: [
                                            Text(
                                              order.invoiceNumber,
                                              style:
                                                  GoogleFonts.plusJakartaSans(
                                                    fontSize: 11,
                                                    color: AppColors.textMuted,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                            ),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 7,
                                                    vertical: 2,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: order.isDelivery
                                                    ? const Color(0xFFE0F2FE)
                                                    : (order.isDineIn
                                                          ? const Color(
                                                              0xFFFEF3C7,
                                                            )
                                                          : const Color(
                                                              0xFFF3E8FF,
                                                            )),
                                                borderRadius:
                                                    BorderRadius.circular(6),
                                              ),
                                              child: Text(
                                                order.isDelivery
                                                    ? '🛵 Delivery'
                                                    : (order.isDineIn
                                                          ? (order.tableNumber !=
                                                                      null &&
                                                                  order
                                                                      .tableNumber!
                                                                      .trim()
                                                                      .isNotEmpty
                                                              ? '🍽️ Dine In • Meja ${order.tableNumber}'
                                                              : '🍽️ Dine In')
                                                          : '🛍️ Take Away'),
                                                style:
                                                    GoogleFonts.plusJakartaSans(
                                                      fontSize: 10.5,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      color: order.isDelivery
                                                          ? const Color(
                                                              0xFF0369A1,
                                                            )
                                                          : (order.isDineIn
                                                                ? const Color(
                                                                    0xFFB45309,
                                                                  )
                                                                : const Color(
                                                                    0xFF7E22CE,
                                                                  )),
                                                    ),
                                              ),
                                            ),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 7,
                                                    vertical: 2,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: order.isCashPayment
                                                    ? const Color(0xFFFEF9C3)
                                                    : const Color(0xFFECFDF5),
                                                borderRadius:
                                                    BorderRadius.circular(6),
                                              ),
                                              child: Text(
                                                order.isCashPayment
                                                    ? '💵 Tunai'
                                                    : '📱 ${order.paymentMethodLabel}',
                                                style:
                                                    GoogleFonts.plusJakartaSans(
                                                      fontSize: 10.5,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      color: order.isCashPayment
                                                          ? const Color(
                                                              0xFF854D0E,
                                                            )
                                                          : const Color(
                                                              0xFF047857,
                                                            ),
                                                    ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    CurrencyFormatter.format(order.totalAmount),
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w900,
                                      color: AppColors.roastedCoffee,
                                    ),
                                  ),
                                ],
                              ),

                              // Items List (with per-item customization notes)
                              const SizedBox(height: 10),
                              Text(
                                order.items
                                    .map((i) {
                                      final note = (i.notes ?? '').trim();
                                      return note.isNotEmpty
                                          ? '${i.quantity}x ${i.productName} ($note)'
                                          : '${i.quantity}x ${i.productName}';
                                    })
                                    .join(', '),
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 13,
                                  color: AppColors.textSecondary,
                                ),
                              ),

                              // Delivery Address / Phone if delivery order
                              if (order.isDelivery &&
                                  ((order.deliveryAddress ?? '')
                                          .trim()
                                          .isNotEmpty ||
                                      (order.customerPhone ?? '')
                                          .trim()
                                          .isNotEmpty)) ...[
                                const SizedBox(height: 8),
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF0F9FF),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: const Color(0xFFBAE6FD),
                                    ),
                                  ),
                                  child: Text(
                                    [
                                      if ((order.deliveryAddress ?? '')
                                          .trim()
                                          .isNotEmpty)
                                        '📍 ${order.deliveryAddress!.trim()}',
                                      if ((order.customerPhone ?? '')
                                          .trim()
                                          .isNotEmpty)
                                        '📞 ${order.customerPhone!.trim()}',
                                    ].join('  •  '),
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 11.5,
                                      color: const Color(0xFF0C4A6E),
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],

                              // Notes / Address if any
                              if (order.notes != null &&
                                  order.notes!.isNotEmpty) ...[
                                const SizedBox(height: 8),
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF8FAFC),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: const Color(0xFFE2E8F0),
                                    ),
                                  ),
                                  child: Text(
                                    order.notes!,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 11.5,
                                      color: AppColors.textPrimary,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                              ],

                              // ACTION BUTTONS

                              // 1. Perlu Validasi Payment Verification Panel + Action Buttons
                              if (order.isWaitingValidation) ...[
                                const SizedBox(height: 12),
                                _buildPaymentVerificationPanel(
                                  orderProvider,
                                  order,
                                  isUpdating: isUpdating,
                                ),
                                const SizedBox(height: 12),
                                Row(
                                  children: [
                                    Expanded(
                                      flex: 3,
                                      child: SizedBox(
                                        height: 46,
                                        child: ElevatedButton.icon(
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: order.isPaymentPaid
                                                ? AppColors.matchaGreen
                                                : (order.isCashPayment
                                                      ? AppColors.roastedCoffee
                                                      : const Color(0xFFB45309)),
                                            foregroundColor: Colors.white,
                                            elevation: 0,
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                            ),
                                          ),
                                          onPressed: isUpdating
                                              ? null
                                              : () => _confirmAndValidateOrder(
                                                  orderProvider,
                                                  order,
                                                ),
                                          icon: Icon(
                                            order.isPaymentPaid
                                                ? Icons.verified_rounded
                                                : Icons.check_circle_rounded,
                                            size: 18,
                                          ),
                                          label: Text(
                                            order.isPaymentPaid
                                                ? 'Validasi & Masuk Dapur'
                                                : (order.isCashPayment
                                                      ? 'Terima Tunai & Proses'
                                                      : 'Validasi Manual'),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: GoogleFonts.plusJakartaSans(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      flex: 1,
                                      child: SizedBox(
                                        height: 46,
                                        child: OutlinedButton(
                                          style: OutlinedButton.styleFrom(
                                            foregroundColor: AppColors.berryRed,
                                            side: const BorderSide(
                                              color: AppColors.berryRed,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                            ),
                                          ),
                                          onPressed: isUpdating
                                              ? null
                                              : () => _confirmAndRejectOrder(
                                                  orderProvider,
                                                  order,
                                                ),
                                          child: Text(
                                            'Tolak',
                                            style: GoogleFonts.plusJakartaSans(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],

                              // 2. Siap Diambil / Diantar Actions
                              if (order.isReady) ...[
                                const SizedBox(height: 14),
                                SizedBox(
                                  width: double.infinity,
                                  height: 46,
                                  child: ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: order.isDelivery
                                          ? AppColors.coldBrewBlue
                                          : AppColors.matchaGreen,
                                      foregroundColor: Colors.white,
                                      elevation: 0,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                    ),
                                    onPressed: isUpdating
                                        ? null
                                        : () {
                                            if (order.isDelivery) {
                                              _handleStatusUpdate(
                                                orderProvider,
                                                order,
                                                OrderStatuses.delivering,
                                                'Pesanan Kak ${order.customerName ?? "Pelanggan"} sedang diantar kurir!',
                                                AppColors.coldBrewBlue,
                                              );
                                            } else {
                                              _handleStatusUpdate(
                                                orderProvider,
                                                order,
                                                OrderStatuses.completed,
                                                'Pesanan Kak ${order.customerName ?? "Pelanggan"} selesai & diserahkan!',
                                                AppColors.matchaGreen,
                                              );
                                            }
                                          },
                                    icon: Icon(
                                      order.isDelivery
                                          ? Icons.delivery_dining
                                          : Icons.check_circle_outline,
                                      size: 20,
                                    ),
                                    label: Text(
                                      order.isDelivery
                                          ? 'Mulai Antar (Ke Kurir)'
                                          : 'Pesanan Selesai (Diserahkan)',
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ),
                              ],

                              // 3. Sedang Diantar Actions
                              if (order.isDelivering) ...[
                                const SizedBox(height: 14),
                                SizedBox(
                                  width: double.infinity,
                                  height: 46,
                                  child: ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: AppColors.matchaGreen,
                                      foregroundColor: Colors.white,
                                      elevation: 0,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                    ),
                                    onPressed: isUpdating
                                        ? null
                                        : () => _handleStatusUpdate(
                                            orderProvider,
                                            order,
                                            OrderStatuses.completed,
                                            'Pesanan Kak ${order.customerName ?? "Pelanggan"} berhasil sampai ke pelanggan!',
                                            AppColors.matchaGreen,
                                          ),
                                    icon: const Icon(
                                      Icons.done_all_rounded,
                                      size: 20,
                                    ),
                                    label: Text(
                                      'Konfirmasi Pesanan Sampai (Selesai)',
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChip(String label, String key, {bool hasAlert = false}) {
    final isSelected = _selectedFilter == key;
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: () => setState(() => _selectedFilter = key),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected
              ? (hasAlert ? AppColors.berryRed : AppColors.roastedCoffee)
              : (hasAlert ? const Color(0xFFFFECEB) : AppColors.softSand),
          borderRadius: BorderRadius.circular(20),
          border: hasAlert && !isSelected
              ? Border.all(color: AppColors.berryRed.withOpacity(0.5))
              : null,
        ),
        child: Text(
          label,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 12,
            fontWeight: (isSelected || hasAlert)
                ? FontWeight.w700
                : FontWeight.w500,
            color: isSelected
                ? Colors.white
                : (hasAlert ? AppColors.berryRed : AppColors.textSecondary),
          ),
        ),
      ),
    );
  }
}
