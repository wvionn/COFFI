import 'dart:typed_data';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../core/utils/currency_formatter.dart';
import '../models/order_model.dart';
import 'store_settings_service.dart';

/// Generates & prints a complete 80mm thermal PDF cafe receipt across
/// Chrome Web, Android, iOS, and Windows using `pdf` + `printing`.
class CustomerReceiptPdfService {
  CustomerReceiptPdfService._();

  static String _paymentLabel(String method) {
    switch (method.toLowerCase()) {
      case 'qris':
      case 'cashless':
        return 'QRIS (Midtrans)';
      case 'transfer':
        return 'Transfer Bank (VA)';
      case 'cash':
        return 'Tunai di Kasir';
      default:
        return method.toUpperCase();
    }
  }

  static String _formatDate(DateTime dt) {
    try {
      return DateFormat('dd MMM yyyy, HH:mm', 'id_ID').format(dt.toLocal());
    } catch (_) {
      return DateFormat('dd MMM yyyy, HH:mm').format(dt.toLocal());
    }
  }

  /// Generates raw PDF bytes for an 80mm thermal cafe receipt.
  static Future<Uint8List> generateReceiptPdf({
    required OrderModel order,
    required bool isPaid,
    String? customerEmail,
    String? referenceNumber,
  }) async {
    final doc = pw.Document();
    final outletName = StoreSettingsService.instance.outletName;
    final dateStr = _formatDate(order.createdAt);

    final mono = pw.Font.courier();
    final monoBold = pw.Font.courierBold();

    final baseStyle = pw.TextStyle(font: mono, fontSize: 8.5, lineSpacing: 2);
    final boldStyle =
        pw.TextStyle(font: monoBold, fontSize: 8.5, lineSpacing: 2);
    final mutedStyle = pw.TextStyle(
      font: mono,
      fontSize: 7.5,
      color: PdfColors.grey700,
    );

    pw.Widget dashedDivider() => pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 5),
          child: pw.Text(
            '----------------------------------------',
            style: pw.TextStyle(
              font: mono,
              fontSize: 7,
              color: PdfColors.grey600,
            ),
          ),
        );

    pw.Widget kvRow(String left, String right, {bool bold = false}) =>
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Expanded(
                child: pw.Text(left, style: bold ? boldStyle : baseStyle),
              ),
              pw.SizedBox(width: 8),
              pw.Text(
                right,
                style: bold ? boldStyle : baseStyle,
                textAlign: pw.TextAlign.right,
              ),
            ],
          ),
        );

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.roll80.copyWith(
          marginTop: 10,
          marginBottom: 14,
          marginLeft: 10,
          marginRight: 10,
        ),
        build: (context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              // Store Header
              pw.Center(
                child: pw.Text(
                  outletName.toUpperCase(),
                  style: pw.TextStyle(
                    font: monoBold,
                    fontSize: 13,
                    letterSpacing: 1.2,
                  ),
                  textAlign: pw.TextAlign.center,
                ),
              ),
              pw.SizedBox(height: 2),
              pw.Center(
                child: pw.Text(
                  'Modern Cafe POS & Self-Order',
                  style: mutedStyle,
                ),
              ),
              pw.SizedBox(height: 6),

              // Queue Number Box
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(
                  vertical: 5,
                  horizontal: 8,
                ),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.black, width: 1),
                  borderRadius: const pw.BorderRadius.all(
                    pw.Radius.circular(4),
                  ),
                ),
                child: pw.Column(
                  children: [
                    pw.Text(
                      'NOMOR ANTREAN',
                      style: pw.TextStyle(font: monoBold, fontSize: 7.5),
                    ),
                    pw.SizedBox(height: 1),
                    pw.Text(
                      order.displayQueueNumber,
                      style: pw.TextStyle(font: monoBold, fontSize: 18),
                    ),
                    pw.Text(
                      isPaid ? '[ LUNAS ]' : '[ MENUNGGU PEMBAYARAN ]',
                      style: pw.TextStyle(font: monoBold, fontSize: 8),
                    ),
                  ],
                ),
              ),

              dashedDivider(),

              // Metadata
              kvRow('Invoice', order.invoiceNumber, bold: true),
              kvRow('Tanggal', '$dateStr WIB'),
              kvRow('Pemesan', order.customerName ?? 'Pelanggan'),
              if (customerEmail != null && customerEmail.trim().isNotEmpty)
                kvRow('Email', customerEmail.trim()),
              kvRow('Tipe', order.orderTypeLabel),
              kvRow('Bayar', _paymentLabel(order.resolvedPaymentMethod)),
              if (referenceNumber != null && referenceNumber.trim().isNotEmpty)
                kvRow('Ref', referenceNumber.trim()),

              dashedDivider(),

              pw.Text('RINCIAN PESANAN', style: boldStyle),
              pw.SizedBox(height: 4),

              // Items
              ...order.items.map(
                (item) => pw.Padding(
                  padding: const pw.EdgeInsets.only(bottom: 4),
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      kvRow(
                        '${item.quantity}x ${item.productName}',
                        CurrencyFormatter.formatRupiah(item.subtotal),
                        bold: true,
                      ),
                      pw.Text(
                        '   @ ${CurrencyFormatter.formatRupiah(item.unitPrice)}',
                        style: mutedStyle,
                      ),
                      if (item.notes != null && item.notes!.trim().isNotEmpty)
                        pw.Text(
                          '   Catatan: ${item.notes!.trim()}',
                          style: mutedStyle,
                        ),
                    ],
                  ),
                ),
              ),

              if (order.notes != null && order.notes!.trim().isNotEmpty) ...[
                pw.SizedBox(height: 2),
                pw.Text(
                  'Catatan Order: ${order.notes!.trim()}',
                  style: mutedStyle,
                ),
              ],

              dashedDivider(),

              // Totals
              kvRow(
                'Subtotal',
                CurrencyFormatter.formatRupiah(order.subtotalAmount),
              ),
              if (order.taxAmount > 0)
                kvRow(
                  order.effectiveTaxLabel,
                  CurrencyFormatter.formatRupiah(order.taxAmount),
                ),
              pw.SizedBox(height: 3),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(
                    'TOTAL BAYAR',
                    style: pw.TextStyle(font: monoBold, fontSize: 10),
                  ),
                  pw.Text(
                    CurrencyFormatter.formatRupiah(order.totalAmount),
                    style: pw.TextStyle(font: monoBold, fontSize: 10.5),
                  ),
                ],
              ),

              dashedDivider(),

              // Footer
              pw.Center(
                child: pw.Text(
                  'Terima Kasih Atas Kunjungan Anda!',
                  style: boldStyle,
                  textAlign: pw.TextAlign.center,
                ),
              ),
              pw.SizedBox(height: 2),
              pw.Center(
                child: pw.Text(
                  'Tunjukkan struk ini atau antrean ${order.displayQueueNumber}\nsaat pengambilan pesanan.',
                  style: mutedStyle,
                  textAlign: pw.TextAlign.center,
                ),
              ),
            ],
          );
        },
      ),
    );

    return doc.save();
  }

  /// Opens the native print / Save-as-PDF preview dialog (Chrome Web, Android, Windows, iOS).
  static Future<void> printOrSaveReceipt({
    required OrderModel order,
    required bool isPaid,
    String? customerEmail,
    String? referenceNumber,
  }) async {
    final safeName = order.invoiceNumber
        .replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    await Printing.layoutPdf(
      name: 'Struk_$safeName.pdf',
      onLayout: (_) => generateReceiptPdf(
        order: order,
        isPaid: isPaid,
        customerEmail: customerEmail,
        referenceNumber: referenceNumber,
      ),
    );
  }

  /// Plain-text formatted receipt for quick Copy to Clipboard fallback.
  static String buildPlainTextReceipt({
    required OrderModel order,
    required bool isPaid,
    String? customerEmail,
    String? referenceNumber,
  }) {
    final outletName = StoreSettingsService.instance.outletName;
    final dateStr = _formatDate(order.createdAt);
    final buf = StringBuffer();
    buf.writeln('=== $outletName ===');
    buf.writeln('No. Invoice : ${order.invoiceNumber}');
    buf.writeln('Antrean     : ${order.displayQueueNumber}');
    buf.writeln('Tanggal     : $dateStr WIB');
    buf.writeln('Pemesan     : ${order.customerName ?? 'Pelanggan'}');
    if (customerEmail != null && customerEmail.trim().isNotEmpty) {
      buf.writeln('Email       : ${customerEmail.trim()}');
    }
    buf.writeln('Tipe        : ${order.orderTypeLabel}');
    buf.writeln('Pembayaran  : ${_paymentLabel(order.resolvedPaymentMethod)}');
    buf.writeln('Status      : ${isPaid ? 'LUNAS' : 'MENUNGGU PEMBAYARAN'}');
    if (referenceNumber != null && referenceNumber.trim().isNotEmpty) {
      buf.writeln('Ref         : ${referenceNumber.trim()}');
    }
    buf.writeln('------------------------------');
    for (final item in order.items) {
      buf.writeln(
        '${item.quantity}x ${item.productName} — ${CurrencyFormatter.formatRupiah(item.subtotal)}',
      );
      if (item.notes != null && item.notes!.trim().isNotEmpty) {
        buf.writeln('   (${item.notes!.trim()})');
      }
    }
    if (order.notes != null && order.notes!.trim().isNotEmpty) {
      buf.writeln('Catatan: ${order.notes!.trim()}');
    }
    buf.writeln('------------------------------');
    buf.writeln(
      'Subtotal : ${CurrencyFormatter.formatRupiah(order.subtotalAmount)}',
    );
    if (order.taxAmount > 0) {
      buf.writeln(
        '${order.effectiveTaxLabel} : ${CurrencyFormatter.formatRupiah(order.taxAmount)}',
      );
    }
    buf.writeln(
      'TOTAL    : ${CurrencyFormatter.formatRupiah(order.totalAmount)}',
    );
    buf.writeln('==============================');
    return buf.toString();
  }
}
