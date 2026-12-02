import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../models/order_model.dart';
import '../../../services/customer_receipt_pdf_service.dart';
import '../../../services/midtrans_payment_service.dart';
import '../../../services/store_settings_service.dart';

/// Complete digital receipt & invoice dialog shown immediately after customer
/// payment or when reopened from Status & Riwayat Pesanan.
/// Supports real PDF/Print (Chrome Web, Android, Windows) & Resend Email Invoice.
class CustomerReceiptDialog extends StatefulWidget {
  final OrderModel order;
  final bool isPaid;
  final String? customerEmail;
  final String? referenceNumber;
  final bool initialEmailSent;
  final String? initialEmailMessage;

  const CustomerReceiptDialog({
    super.key,
    required this.order,
    required this.isPaid,
    this.customerEmail,
    this.referenceNumber,
    this.initialEmailSent = false,
    this.initialEmailMessage,
  });

  static Future<void> show(
    BuildContext context, {
    required OrderModel order,
    required bool isPaid,
    String? customerEmail,
    String? referenceNumber,
    bool initialEmailSent = false,
    String? initialEmailMessage,
  }) {
    return showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (_) => CustomerReceiptDialog(
        order: order,
        isPaid: isPaid,
        customerEmail: customerEmail,
        referenceNumber: referenceNumber,
        initialEmailSent: initialEmailSent,
        initialEmailMessage: initialEmailMessage,
      ),
    );
  }

  @override
  State<CustomerReceiptDialog> createState() => _CustomerReceiptDialogState();
}

class _CustomerReceiptDialogState extends State<CustomerReceiptDialog> {
  bool _isPrinting = false;
  bool _isSendingEmail = false;
  late bool _emailSent;
  String? _emailStatusMessage;
  late String _targetEmail;

  @override
  void initState() {
    super.initState();
    _emailSent = widget.initialEmailSent;
    _emailStatusMessage = widget.initialEmailMessage;
    final rawEmail =
        (widget.customerEmail ?? widget.order.customerEmail ?? '').trim();
    _targetEmail =
        rawEmail.toLowerCase().endsWith('@coffi.com') ? '' : rawEmail;
  }

  String _paymentLabel(String method) {
    switch (method.toLowerCase()) {
      case 'qris':
      case 'cashless':
        return 'QRIS (Midtrans)';
      case 'transfer':
        return 'Transfer Bank (VA Midtrans)';
      case 'cash':
        return 'Tunai di Kasir';
      default:
        return method.toUpperCase();
    }
  }

  Future<void> _handlePrintPdf() async {
    if (_isPrinting) return;
    setState(() => _isPrinting = true);
    try {
      await CustomerReceiptPdfService.printOrSaveReceipt(
        order: widget.order,
        isPaid: widget.isPaid,
        customerEmail: _targetEmail.isNotEmpty ? _targetEmail : null,
        referenceNumber: widget.referenceNumber,
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal membuka dialog cetak struk: $e'),
          backgroundColor: AppColors.berryRed,
        ),
      );
    } finally {
      if (mounted) setState(() => _isPrinting = false);
    }
  }

  Future<void> _handleCopyText() async {
    final text = CustomerReceiptPdfService.buildPlainTextReceipt(
      order: widget.order,
      isPaid: widget.isPaid,
      customerEmail: _targetEmail.isNotEmpty ? _targetEmail : null,
      referenceNumber: widget.referenceNumber,
    );
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Teks struk lengkap berhasil disalin ke clipboard.'),
        backgroundColor: AppColors.figmaCoffee,
      ),
    );
  }

  Future<void> _handleSendOrResendEmail() async {
    if (_isSendingEmail) return;

    String emailToUse = _targetEmail.trim();
    if (emailToUse.isEmpty || !emailToUse.contains('@')) {
      final entered = await _promptEmailInput();
      if (entered == null || entered.trim().isEmpty) return;
      emailToUse = entered.trim();
    }

    setState(() {
      _targetEmail = emailToUse;
      _isSendingEmail = true;
    });

    final result = await MidtransPaymentService.instance.sendInvoiceEmail(
      order: widget.order,
      toEmail: emailToUse,
      paymentStatus: widget.isPaid ? 'paid' : 'pending',
    );

    if (!mounted) return;
    setState(() {
      _isSendingEmail = false;
      _emailSent = result.sent;
      _emailStatusMessage = result.message;
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(result.message),
        backgroundColor:
            result.sent ? AppColors.matchaGreen : AppColors.amberOrange,
      ),
    );
  }

  Future<String?> _promptEmailInput() async {
    final controller = TextEditingController(text: _targetEmail);
    try {
      return await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: Text(
            'Kirim Invoice ke Email',
            style: GoogleFonts.plusJakartaSans(
              fontWeight: FontWeight.w800,
              fontSize: 16,
              color: AppColors.figmaCoffee,
            ),
          ),
          content: TextField(
            controller: controller,
            keyboardType: TextInputType.emailAddress,
            autofocus: true,
            decoration: InputDecoration(
              labelText: 'Alamat Email',
              hintText: 'nama@gmail.com',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Batal'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.figmaCoffee,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: () => Navigator.pop(ctx, controller.text.trim()),
              child: const Text('Kirim'),
            ),
          ],
        ),
      );
    } finally {
      controller.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final outletName = StoreSettingsService.instance.outletName;
    String dateStr;
    try {
      dateStr = DateFormat('dd MMM yyyy, HH:mm', 'id_ID')
          .format(widget.order.createdAt.toLocal());
    } catch (_) {
      dateStr = DateFormat('dd MMM yyyy, HH:mm')
          .format(widget.order.createdAt.toLocal());
    }

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440, maxHeight: 720),
        child: Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(26),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.18),
                blurRadius: 24,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Top Coffee Banner Header
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(20, 20, 16, 18),
                decoration: const BoxDecoration(
                  color: AppColors.figmaCoffee,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: widget.isPaid
                                ? const Color(0xFFDCFCE7)
                                : const Color(0xFFFEF3C7),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                widget.isPaid
                                    ? Icons.verified_rounded
                                    : Icons.schedule_rounded,
                                size: 14,
                                color: widget.isPaid
                                    ? const Color(0xFF166534)
                                    : const Color(0xFF92400E),
                              ),
                              const SizedBox(width: 5),
                              Text(
                                widget.isPaid
                                    ? 'PEMBAYARAN LUNAS'
                                    : 'MENUNGGU BAYAR DI KASIR',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800,
                                  color: widget.isPaid
                                      ? const Color(0xFF166534)
                                      : const Color(0xFF92400E),
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(
                            Icons.close_rounded,
                            color: Colors.white70,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      outletName,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 19,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                        letterSpacing: 0.4,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'STRUK & INVOICE DIGITAL',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFFE6D5C3),
                        letterSpacing: 1.0,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.14),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        children: [
                          Text(
                            'NOMOR ANTREAN',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFFE6D5C3),
                              letterSpacing: 0.8,
                            ),
                          ),
                          Text(
                            widget.order.displayQueueNumber,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 28,
                              fontWeight: FontWeight.w900,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              // Scrollable Receipt Body
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
                  physics: const BouncingScrollPhysics(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Email delivery status pill
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: _emailSent
                              ? const Color(0xFFECFDF5)
                              : const Color(0xFFFFFBEB),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: _emailSent
                                ? const Color(0xFF86EFAC)
                                : const Color(0xFFFDE68A),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              _emailSent
                                  ? Icons.mark_email_read_rounded
                                  : Icons.mail_outline_rounded,
                              size: 18,
                              color: _emailSent
                                  ? const Color(0xFF15803D)
                                  : const Color(0xFFB45309),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _emailStatusMessage ??
                                    (_emailSent
                                        ? 'Invoice telah dikirim ke $_targetEmail'
                                        : (_targetEmail.isNotEmpty
                                            ? 'Invoice siap dikirim ke $_targetEmail'
                                            : 'Tambahkan email untuk kirim invoice')),
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: _emailSent
                                      ? const Color(0xFF166534)
                                      : const Color(0xFF92400E),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 14),

                      // Order Metadata Box
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFAF6F2),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: const Color(0xFFEADBCE)),
                        ),
                        child: Column(
                          children: [
                            _metaRow('No. Invoice', widget.order.invoiceNumber,
                                bold: true),
                            _metaRow('Tanggal', '$dateStr WIB'),
                            _metaRow(
                              'Pemesan',
                              widget.order.customerName?.isNotEmpty == true
                                  ? widget.order.customerName!
                                  : 'Pelanggan',
                            ),
                            if (_targetEmail.isNotEmpty)
                              _metaRow('Email', _targetEmail),
                            _metaRow('Tipe Pesanan', widget.order.orderTypeLabel),
                            _metaRow(
                              'Pembayaran',
                              _paymentLabel(widget.order.resolvedPaymentMethod),
                              bold: true,
                            ),
                            if (widget.referenceNumber != null &&
                                widget.referenceNumber!.trim().isNotEmpty)
                              _metaRow(
                                'Ref. Midtrans',
                                widget.referenceNumber!.trim(),
                              ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 16),

                      Text(
                        'RINCIAN PESANAN',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.8,
                          color: const Color(0xFFA18A7B),
                        ),
                      ),
                      const SizedBox(height: 8),

                      ...widget.order.items.map(
                        (item) => Container(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          decoration: const BoxDecoration(
                            border: Border(
                              bottom: BorderSide(color: Color(0xFFF0E7DD)),
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${item.quantity}x ${item.productName}',
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.figmaCoffee,
                                      ),
                                    ),
                                    Text(
                                      '@ ${CurrencyFormatter.formatRupiah(item.unitPrice)}',
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 11,
                                        color: const Color(0xFF9E8E82),
                                      ),
                                    ),
                                    if (item.notes != null &&
                                        item.notes!.trim().isNotEmpty)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 2),
                                        child: Text(
                                          'Catatan: ${item.notes!.trim()}',
                                          style: GoogleFonts.plusJakartaSans(
                                            fontSize: 11,
                                            fontStyle: FontStyle.italic,
                                            color: const Color(0xFF8C7769),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 10),
                              Text(
                                CurrencyFormatter.formatRupiah(item.subtotal),
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.figmaCoffee,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                      if (widget.order.notes != null &&
                          widget.order.notes!.trim().isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFAF6F2),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFFEADBCE)),
                          ),
                          child: Text(
                            'Catatan Pesanan: ${widget.order.notes!.trim()}',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 11.5,
                              color: AppColors.figmaCoffee,
                            ),
                          ),
                        ),
                      ],

                      const SizedBox(height: 12),

                      // Totals Summary
                      _metaRow(
                        'Subtotal',
                        CurrencyFormatter.formatRupiah(
                          widget.order.subtotalAmount,
                        ),
                      ),
                      if (widget.order.taxAmount > 0)
                        _metaRow(
                          widget.order.effectiveTaxLabel,
                          CurrencyFormatter.formatRupiah(
                            widget.order.taxAmount,
                          ),
                        ),
                      const Divider(height: 18, color: Color(0xFFEADBCE)),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Total Pembayaran',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                              color: AppColors.figmaCoffee,
                            ),
                          ),
                          Text(
                            CurrencyFormatter.formatRupiah(
                              widget.order.totalAmount,
                            ),
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 17,
                              fontWeight: FontWeight.w900,
                              color: AppColors.figmaCoffee,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),

              // Bottom Action Buttons
              Container(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.vertical(
                    bottom: Radius.circular(26),
                  ),
                  border: Border(
                    top: BorderSide(color: Color(0xFFEADBCE)),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: double.infinity,
                      height: 46,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.figmaCoffee,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: _isPrinting ? null : _handlePrintPdf,
                        icon: _isPrinting
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.print_rounded, size: 19),
                        label: Text(
                          _isPrinting
                              ? 'Menyiapkan PDF Struk...'
                              : 'Cetak Struk / Simpan PDF',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppColors.figmaCoffee,
                              side: const BorderSide(
                                color: Color(0xFFD6C2B2),
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              padding: const EdgeInsets.symmetric(vertical: 10),
                            ),
                            onPressed: _isSendingEmail
                                ? null
                                : _handleSendOrResendEmail,
                            icon: _isSendingEmail
                                ? const SizedBox(
                                    width: 15,
                                    height: 15,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: AppColors.figmaCoffee,
                                    ),
                                  )
                                : const Icon(Icons.email_outlined, size: 17),
                            label: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                _emailSent ? 'Kirim Ulang Email' : 'Kirim Email',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppColors.figmaCoffee,
                              side: const BorderSide(
                                color: Color(0xFFD6C2B2),
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              padding: const EdgeInsets.symmetric(vertical: 10),
                            ),
                            onPressed: _handleCopyText,
                            icon: const Icon(Icons.copy_rounded, size: 16),
                            label: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                'Salin Struk',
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
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _metaRow(String label, String value, {bool bold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12,
              color: const Color(0xFF8C7769),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12,
                fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
                color: AppColors.figmaCoffee,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
