import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image/image.dart' as img;
import 'package:intl/intl.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../models/order_model.dart';
import '../../../services/receipt_image_saver.dart';
import '../../../services/store_settings_service.dart';

/// Complete digital receipt dialog shown after customer order validation
/// or when reopened from Status & Riwayat Pesanan.
/// Supports direct JPEG receipt image download across Web & Mobile/Desktop.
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
  final GlobalKey _receiptBoundaryKey = GlobalKey();
  bool _isDownloading = false;
  late String _targetEmail;

  @override
  void initState() {
    super.initState();
    final rawEmail =
        (widget.customerEmail ?? widget.order.customerEmail ?? '').trim();
    _targetEmail = rawEmail.toLowerCase().endsWith('@coffi.com')
        ? ''
        : rawEmail;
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

  Future<void> _handleDownloadReceipt() async {
    if (_isDownloading) return;
    setState(() => _isDownloading = true);

    try {
      await WidgetsBinding.instance.endOfFrame;
      final renderObject = _receiptBoundaryKey.currentContext
          ?.findRenderObject();
      if (renderObject is! RenderRepaintBoundary) {
        throw StateError('Tampilan receipt belum siap.');
      }

      final ui.Image uiImage = await renderObject.toImage(pixelRatio: 2.5);
      final ByteData? byteData = await uiImage.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      final width = uiImage.width;
      final height = uiImage.height;
      uiImage.dispose();

      if (byteData == null) {
        throw StateError('Gagal membaca gambar receipt.');
      }

      final rgbaImage = img.Image.fromBytes(
        width: width,
        height: height,
        bytes: byteData.buffer,
        numChannels: 4,
        order: img.ChannelOrder.rgba,
      );

      // Composite onto solid white canvas so JPEG never has dark alpha edges
      final flattened = img.Image(width: width, height: height, numChannels: 3);
      img.fill(flattened, color: img.ColorRgb8(255, 255, 255));
      img.compositeImage(flattened, rgbaImage);

      final jpgBytes = Uint8List.fromList(
        img.encodeJpg(flattened, quality: 92),
      );
      final safeInvoice = widget.order.invoiceNumber.replaceAll(
        RegExp(r'[^A-Za-z0-9_-]'),
        '_',
      );
      final fileName = 'Receipt_$safeInvoice.jpg';
      await saveReceiptJpg(jpgBytes, fileName);

      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Receipt berhasil diunduh.'),
            backgroundColor: AppColors.matchaGreen,
          ),
        );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('Gagal mengunduh receipt: $e'),
            backgroundColor: AppColors.berryRed,
          ),
        );
    } finally {
      if (mounted) setState(() => _isDownloading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final outletName = StoreSettingsService.instance.outletName;
    String dateStr;
    try {
      dateStr = DateFormat(
        'dd MMM yyyy, HH:mm',
        'id_ID',
      ).format(widget.order.createdAt.toLocal());
    } catch (_) {
      dateStr = DateFormat(
        'dd MMM yyyy, HH:mm',
      ).format(widget.order.createdAt.toLocal());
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
          child: ClipRRect(
            borderRadius: BorderRadius.circular(26),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Scrollable Receipt Area with floating Close Button outside RepaintBoundary
                Flexible(
                  child: Stack(
                    children: [
                      SingleChildScrollView(
                        physics: const BouncingScrollPhysics(),
                        child: RepaintBoundary(
                          key: _receiptBoundaryKey,
                          child: Container(
                            color: Colors.white,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                // Top Coffee Banner Header
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.fromLTRB(
                                    20,
                                    20,
                                    20,
                                    18,
                                  ),
                                  color: AppColors.figmaCoffee,
                                  child: Column(
                                    children: [
                                      Align(
                                        alignment: Alignment.centerLeft,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 4,
                                          ),
                                          decoration: BoxDecoration(
                                            color: widget.isPaid
                                                ? const Color(0xFFDCFCE7)
                                                : const Color(0xFFFEF3C7),
                                            borderRadius: BorderRadius.circular(
                                              999,
                                            ),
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
                                                    : 'MENUNGGU PEMBAYARAN',
                                                style:
                                                    GoogleFonts.plusJakartaSans(
                                                      fontSize: 10.5,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      color: widget.isPaid
                                                          ? const Color(
                                                              0xFF166534,
                                                            )
                                                          : const Color(
                                                              0xFF92400E,
                                                            ),
                                                    ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 10),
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
                                        'RECEIPT DIGITAL',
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
                                          borderRadius: BorderRadius.circular(
                                            14,
                                          ),
                                        ),
                                        child: Column(
                                          children: [
                                            Text(
                                              'NOMOR ANTREAN',
                                              style:
                                                  GoogleFonts.plusJakartaSans(
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.w700,
                                                    color: const Color(
                                                      0xFFE6D5C3,
                                                    ),
                                                    letterSpacing: 0.8,
                                                  ),
                                            ),
                                            Text(
                                              widget.order.displayQueueNumber,
                                              style:
                                                  GoogleFonts.plusJakartaSans(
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

                                // Receipt Body Content
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    20,
                                    16,
                                    20,
                                    18,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      // Order Metadata Box
                                      Container(
                                        padding: const EdgeInsets.all(14),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFFAF6F2),
                                          borderRadius: BorderRadius.circular(
                                            16,
                                          ),
                                          border: Border.all(
                                            color: const Color(0xFFEADBCE),
                                          ),
                                        ),
                                        child: Column(
                                          children: [
                                            _metaRow(
                                              'No. Invoice',
                                              widget.order.invoiceNumber,
                                              bold: true,
                                            ),
                                            _metaRow('Tanggal', '$dateStr WIB'),
                                            _metaRow(
                                              'Pemesan',
                                              widget
                                                          .order
                                                          .customerName
                                                          ?.isNotEmpty ==
                                                      true
                                                  ? widget.order.customerName!
                                                  : 'Pelanggan',
                                            ),
                                            if (_targetEmail.isNotEmpty)
                                              _metaRow('Email', _targetEmail),
                                            _metaRow(
                                              'Tipe Pesanan',
                                              widget.order.orderTypeLabel,
                                            ),
                                            _metaRow(
                                              'Pembayaran',
                                              _paymentLabel(
                                                widget
                                                    .order
                                                    .resolvedPaymentMethod,
                                              ),
                                              bold: true,
                                            ),
                                            if (widget.referenceNumber !=
                                                    null &&
                                                widget.referenceNumber!
                                                    .trim()
                                                    .isNotEmpty)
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
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 8,
                                          ),
                                          decoration: const BoxDecoration(
                                            border: Border(
                                              bottom: BorderSide(
                                                color: Color(0xFFF0E7DD),
                                              ),
                                            ),
                                          ),
                                          child: Row(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    Text(
                                                      '${item.quantity}x ${item.productName}',
                                                      style:
                                                          GoogleFonts.plusJakartaSans(
                                                            fontSize: 13,
                                                            fontWeight:
                                                                FontWeight.w700,
                                                            color: AppColors
                                                                .figmaCoffee,
                                                          ),
                                                    ),
                                                    Text(
                                                      '@ ${CurrencyFormatter.formatRupiah(item.unitPrice)}',
                                                      style:
                                                          GoogleFonts.plusJakartaSans(
                                                            fontSize: 11,
                                                            color: const Color(
                                                              0xFF9E8E82,
                                                            ),
                                                          ),
                                                    ),
                                                    if (item.notes != null &&
                                                        item.notes!
                                                            .trim()
                                                            .isNotEmpty)
                                                      Padding(
                                                        padding:
                                                            const EdgeInsets.only(
                                                              top: 2,
                                                            ),
                                                        child: Text(
                                                          'Catatan: ${item.notes!.trim()}',
                                                          style:
                                                              GoogleFonts.plusJakartaSans(
                                                                fontSize: 11,
                                                                fontStyle:
                                                                    FontStyle
                                                                        .italic,
                                                                color:
                                                                    const Color(
                                                                      0xFF8C7769,
                                                                    ),
                                                              ),
                                                        ),
                                                      ),
                                                  ],
                                                ),
                                              ),
                                              const SizedBox(width: 10),
                                              Text(
                                                CurrencyFormatter.formatRupiah(
                                                  item.subtotal,
                                                ),
                                                style:
                                                    GoogleFonts.plusJakartaSans(
                                                      fontSize: 13,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      color:
                                                          AppColors.figmaCoffee,
                                                    ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),

                                      if (widget.order.notes != null &&
                                          widget.order.notes!
                                              .trim()
                                              .isNotEmpty) ...[
                                        const SizedBox(height: 10),
                                        Container(
                                          width: double.infinity,
                                          padding: const EdgeInsets.all(10),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFFAF6F2),
                                            borderRadius: BorderRadius.circular(
                                              10,
                                            ),
                                            border: Border.all(
                                              color: const Color(0xFFEADBCE),
                                            ),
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
                                      const Divider(
                                        height: 18,
                                        color: Color(0xFFEADBCE),
                                      ),
                                      Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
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
                                      const SizedBox(height: 14),
                                      Center(
                                        child: Text(
                                          'Terima kasih telah memesan di $outletName',
                                          textAlign: TextAlign.center,
                                          style: GoogleFonts.plusJakartaSans(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            color: const Color(0xFF9E8E82),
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
                      ),

                      // Close button placed outside RepaintBoundary so it does not appear on downloaded image
                      Positioned(
                        top: 12,
                        right: 10,
                        child: IconButton(
                          tooltip: 'Tutup',
                          visualDensity: VisualDensity.compact,
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(
                            Icons.close_rounded,
                            color: Colors.white70,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // Bottom Download Receipt Button
                Container(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    border: Border(top: BorderSide(color: Color(0xFFEADBCE))),
                  ),
                  child: SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.figmaCoffee,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: _isDownloading
                          ? null
                          : _handleDownloadReceipt,
                      icon: _isDownloading
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.download_rounded, size: 20),
                      label: Text(
                        _isDownloading
                            ? 'Mengunduh Receipt...'
                            : 'Download Receipt',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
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
