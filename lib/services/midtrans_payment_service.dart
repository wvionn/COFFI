import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/order_model.dart';
import 'store_settings_service.dart';
import 'supabase_service.dart';

class MidtransChargeResult {
  final bool success;
  final String? orderId;
  final String? midtransOrderId;
  final String? transactionId;
  final String transactionStatus;
  final String paymentType;
  final double grossAmount;
  final String? qrString;
  final String? qrUrl;
  final String? vaNumber;
  final String? bankName;
  final DateTime? expiresAt;
  final bool isSandbox;
  final String? sandboxScanUrl;
  final String? simulatorUrl;
  final String? errorMessage;

  const MidtransChargeResult({
    required this.success,
    this.orderId,
    this.midtransOrderId,
    this.transactionId,
    this.transactionStatus = 'pending',
    this.paymentType = 'qris',
    this.grossAmount = 0,
    this.qrString,
    this.qrUrl,
    this.vaNumber,
    this.bankName,
    this.expiresAt,
    this.isSandbox = true,
    this.sandboxScanUrl,
    this.simulatorUrl,
    this.errorMessage,
  });

  bool get hasQr =>
      (qrString != null && qrString!.trim().isNotEmpty) ||
      (qrUrl != null && qrUrl!.trim().isNotEmpty);

  bool get hasVa => vaNumber != null && vaNumber!.trim().isNotEmpty;

  bool get isExpired =>
      expiresAt != null && DateTime.now().isAfter(expiresAt!);
}

class MidtransStatusResult {
  final String transactionStatus;
  final bool isPaid;
  final bool isFailed;
  final bool emailSent;
  final String? emailMessage;
  final String? errorMessage;

  const MidtransStatusResult({
    this.transactionStatus = 'pending',
    this.isPaid = false,
    this.isFailed = false,
    this.emailSent = false,
    this.emailMessage,
    this.errorMessage,
  });
}

class InvoiceEmailResult {
  final bool sent;
  final String message;

  const InvoiceEmailResult({required this.sent, required this.message});
}

/// Service bridging Flutter checkout with Supabase Edge Functions for:
/// 1. Midtrans Core API (QRIS & Bank Transfer Virtual Account)
/// 2. Live payment status polling & Realtime verification
/// 3. Automated / manual HTML Invoice Email dispatch via Resend
class MidtransPaymentService {
  static final MidtransPaymentService instance =
      MidtransPaymentService._internal();
  MidtransPaymentService._internal();

  SupabaseService get _sb => SupabaseService.instance;

  /// Creates a real Midtrans Core API transaction (QRIS or VA) via Supabase Edge Function.
  Future<MidtransChargeResult> createCharge({
    required OrderModel order,
    required String paymentType, // 'qris' or 'transfer'
    String bank = 'bca',
    String? customerEmail,
  }) async {
    if (!_sb.isConnected && !(await _sb.ensureConnected())) {
      return const MidtransChargeResult(
        success: false,
        errorMessage:
            'Koneksi Supabase tidak tersedia. Pastikan perangkat terhubung ke internet.',
      );
    }

    try {
      final cleanEmail = (customerEmail ?? order.customerEmail ?? '').trim();
      final response = await _sb.client.functions
          .invoke(
            'create-midtrans-payment',
            body: {
              'action': 'charge',
              'order_id': order.id,
              'invoice_number': order.invoiceNumber,
              'gross_amount': order.totalAmount.round(),
              'tax_amount': order.taxAmount.round(),
              'payment_type': paymentType,
              'bank': bank.toLowerCase(),
              'customer_name': order.customerName ?? 'Pelanggan',
              'customer_email': cleanEmail,
              'items': order.items
                  .map(
                    (i) => {
                      'id': i.id,
                      'product_id': i.productId,
                      'product_name': i.productName,
                      'quantity': i.quantity,
                      'unit_price': i.unitPrice.round(),
                      'subtotal': i.subtotal.round(),
                      'notes': i.notes,
                    },
                  )
                  .toList(),
            },
          )
          .timeout(const Duration(seconds: 25));

      final data = _asMap(response.data);
      if (response.status >= 400 || data['error'] != null) {
        return MidtransChargeResult(
          success: false,
          errorMessage: _extractError(
            data,
            'Gagal membuat transaksi Midtrans (HTTP ${response.status}).',
          ),
        );
      }

      DateTime? expiresAt;
      if (data['expires_at'] != null) {
        expiresAt = DateTime.tryParse(data['expires_at'].toString())?.toLocal();
      }

      final resolvedPaymentType =
          (data['payment_type']?.toString() ?? paymentType)
              .trim()
              .toLowerCase();
      final rawTxStatus =
          (data['transaction_status']?.toString() ?? 'pending')
              .trim()
              .toLowerCase();
      final isAlreadySettled =
          data['already_paid'] == true ||
          rawTxStatus == 'settlement' ||
          rawTxStatus == 'capture';

      final rawQrString = data['qr_string']?.toString().trim();
      final rawQrUrl = data['qr_url']?.toString().trim();
      final rawVaNumber = data['va_number']?.toString().trim();
      final qrString =
          (rawQrString != null && rawQrString.isNotEmpty) ? rawQrString : null;
      final qrUrl =
          (rawQrUrl != null && rawQrUrl.isNotEmpty) ? rawQrUrl : null;
      final vaNumber =
          (rawVaNumber != null && rawVaNumber.isNotEmpty) ? rawVaNumber : null;

      final requestedType = paymentType.trim().toLowerCase();
      final isTransferCharge =
          requestedType == 'transfer' ||
          requestedType == 'bank_transfer' ||
          resolvedPaymentType == 'transfer' ||
          resolvedPaymentType == 'bank_transfer' ||
          resolvedPaymentType == 'echannel';

      if (!isAlreadySettled) {
        if (!isTransferCharge && qrString == null && qrUrl == null) {
          return const MidtransChargeResult(
            success: false,
            errorMessage:
                'Kode QRIS belum diterima dari server. Silakan coba generate ulang.',
          );
        }
        if (isTransferCharge && vaNumber == null) {
          return const MidtransChargeResult(
            success: false,
            errorMessage:
                'Nomor Virtual Account belum diterima dari server. Silakan coba generate ulang.',
          );
        }
      }

      return MidtransChargeResult(
        success: true,
        orderId: data['order_id']?.toString() ?? order.id,
        midtransOrderId: data['midtrans_order_id']?.toString(),
        transactionId: data['transaction_id']?.toString(),
        transactionStatus:
            data['transaction_status']?.toString() ?? 'pending',
        paymentType: data['payment_type']?.toString() ?? paymentType,
        grossAmount:
            (data['gross_amount'] as num?)?.toDouble() ?? order.totalAmount,
        qrString: qrString,
        qrUrl: qrUrl,
        vaNumber: vaNumber,
        bankName: data['bank_name']?.toString(),
        expiresAt: expiresAt,
        isSandbox: data['is_sandbox'] == true,
        sandboxScanUrl: data['sandbox_scan_url']?.toString(),
        simulatorUrl: data['simulator_url']?.toString(),
      );
    } on TimeoutException {
      debugPrint('Midtrans createCharge timeout');
      return const MidtransChargeResult(
        success: false,
        errorMessage:
            'Koneksi ke server Midtrans timeout. Silakan coba generate ulang.',
      );
    } on FunctionException catch (e) {
      debugPrint('Midtrans createCharge FunctionException: $e');
      final details = _asMap(e.details);
      return MidtransChargeResult(
        success: false,
        errorMessage: _extractError(
          details,
          'Edge Function create-midtrans-payment belum di-deploy atau gagal (${e.status}).',
        ),
      );
    } catch (e) {
      debugPrint('Midtrans createCharge error: $e');
      return MidtransChargeResult(
        success: false,
        errorMessage: 'Gagal menghubungi Midtrans: $e',
      );
    }
  }

  /// Queries live Midtrans transaction status via Edge Function and reconciles DB + email if settled.
  Future<MidtransStatusResult> checkStatus({
    required String orderId,
    required String midtransOrderId,
    String? customerEmail,
  }) async {
    if (!_sb.isConnected && !(await _sb.ensureConnected())) {
      return const MidtransStatusResult(
        errorMessage: 'Tidak terhubung ke Supabase.',
      );
    }

    try {
      final response = await _sb.client.functions
          .invoke(
            'create-midtrans-payment',
            body: {
              'action': 'check_status',
              'order_id': orderId,
              'midtrans_order_id': midtransOrderId,
              'customer_email': (customerEmail ?? '').trim(),
            },
          )
          .timeout(const Duration(seconds: 20));

      final data = _asMap(response.data);
      if (response.status >= 400 || data['error'] != null) {
        return MidtransStatusResult(
          errorMessage: _extractError(
            data,
            'Gagal cek status Midtrans (HTTP ${response.status}).',
          ),
        );
      }

      final isPaid = data['is_paid'] == true;
      final isFailed = data['is_failed'] == true;
      if (isPaid || isFailed) {
        await _sb.fetchOrders();
      }

      return MidtransStatusResult(
        transactionStatus:
            data['transaction_status']?.toString() ?? 'pending',
        isPaid: isPaid,
        isFailed: isFailed,
        emailSent: data['email_sent'] == true,
        emailMessage: data['email_message']?.toString(),
      );
    } catch (e) {
      debugPrint('Midtrans checkStatus error: $e');
      return MidtransStatusResult(
        errorMessage: 'Gagal memeriksa status pembayaran: $e',
      );
    }
  }

  /// 1-click Sandbox settlement via Edge Function (strictly blocked in production).
  /// Marks payment paid, moves order to kitchen (`pending`), and dispatches invoice email.
  Future<MidtransStatusResult> simulateSandboxPayment({
    required String orderId,
    required String midtransOrderId,
    String? customerEmail,
  }) async {
    if (!_sb.isConnected && !(await _sb.ensureConnected())) {
      return const MidtransStatusResult(
        errorMessage: 'Tidak terhubung ke Supabase.',
      );
    }

    try {
      final response = await _sb.client.functions
          .invoke(
            'create-midtrans-payment',
            body: {
              'action': 'simulate_sandbox_pay',
              'order_id': orderId,
              'midtrans_order_id': midtransOrderId,
              'customer_email': (customerEmail ?? '').trim(),
            },
          )
          .timeout(const Duration(seconds: 25));

      final data = _asMap(response.data);
      if (response.status >= 400 || data['error'] != null) {
        return MidtransStatusResult(
          errorMessage: _extractError(
            data,
            'Gagal simulasi bayar Sandbox (HTTP ${response.status}).',
          ),
        );
      }

      final isPaid = data['is_paid'] == true;
      if (isPaid) {
        await _sb.fetchOrders();
      }

      return MidtransStatusResult(
        transactionStatus:
            data['transaction_status']?.toString() ?? 'settlement',
        isPaid: isPaid,
        isFailed: false,
        emailSent: data['email_sent'] == true,
        emailMessage: data['email_message']?.toString(),
      );
    } on FunctionException catch (e) {
      debugPrint('Midtrans simulateSandboxPayment FunctionException: $e');
      final details = _asMap(e.details);
      return MidtransStatusResult(
        errorMessage: _extractError(
          details,
          'Gagal simulasi bayar Sandbox (${e.status}). Pastikan create-midtrans-payment sudah di-deploy ulang.',
        ),
      );
    } catch (e) {
      debugPrint('Midtrans simulateSandboxPayment error: $e');
      return MidtransStatusResult(
        errorMessage: 'Gagal mensimulasikan pembayaran: $e',
      );
    }
  }

  /// Returns a camera-scannable Sandbox scan-to-pay URL for an existing pending order.
  /// Returns null in production mode.
  Future<String?> getSandboxScanUrl(String orderId) async {
    if (!_sb.isConnected && !(await _sb.ensureConnected())) return null;
    try {
      final response = await _sb.client.functions
          .invoke(
            'create-midtrans-payment',
            body: {
              'action': 'sandbox_scan_url',
              'order_id': orderId,
            },
          )
          .timeout(const Duration(seconds: 12));
      final data = _asMap(response.data);
      if (data['is_sandbox'] == true && data['sandbox_scan_url'] != null) {
        return data['sandbox_scan_url'].toString();
      }
      return null;
    } catch (e) {
      debugPrint('getSandboxScanUrl notice ($orderId): $e');
      return null;
    }
  }

  /// Checks Supabase `payments` row directly (fast check when webhook already updated DB).
  Future<Map<String, dynamic>?> fetchPaymentRow(String orderId) async {
    if (!_sb.isConnected && !(await _sb.ensureConnected())) return null;
    try {
      final rows = await _sb.client
          .from('payments')
          .select()
          .eq('order_id', orderId)
          .limit(1);
      if (rows.isEmpty) return null;
      return Map<String, dynamic>.from(rows.first);
    } catch (e) {
      debugPrint('fetchPaymentRow notice ($orderId): $e');
      return null;
    }
  }

  /// Subscribes to Realtime updates on `payments` for a specific [orderId].
  RealtimeChannel? subscribeToPayment(
    String orderId, {
    required void Function(Map<String, dynamic> newRecord) onPaymentUpdated,
  }) {
    if (!_sb.isConnected) return null;
    final channel = _sb.client
        .channel('payment-watch-$orderId-${DateTime.now().millisecondsSinceEpoch}')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'payments',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'order_id',
            value: orderId,
          ),
          callback: (payload) {
            if (payload.newRecord.isNotEmpty) {
              onPaymentUpdated(Map<String, dynamic>.from(payload.newRecord));
            }
          },
        )
        .subscribe();
    return channel;
  }

  Future<void> unsubscribeChannel(RealtimeChannel? channel) async {
    if (channel == null || !_sb.isConnected) return;
    try {
      await _sb.client.removeChannel(channel);
    } catch (_) {}
  }

  /// Sends or resends an HTML Invoice email to [toEmail] via Supabase Edge Function + Resend.
  Future<InvoiceEmailResult> sendInvoiceEmail({
    required OrderModel order,
    required String toEmail,
    String paymentStatus = 'paid',
  }) async {
    final cleanEmail = toEmail.trim().toLowerCase();
    if (cleanEmail.isEmpty ||
        !cleanEmail.contains('@') ||
        cleanEmail.endsWith('@coffi.com')) {
      return const InvoiceEmailResult(
        sent: false,
        message:
            'Masukkan alamat email aktif (bukan akun demo @coffi.com) untuk menerima invoice.',
      );
    }

    if (!_sb.isConnected && !(await _sb.ensureConnected())) {
      return const InvoiceEmailResult(
        sent: false,
        message: 'Tidak terhubung ke server untuk mengirim email.',
      );
    }

    try {
      final settings = StoreSettingsService.instance;
      final response = await _sb.client.functions
          .invoke(
            'send-invoice-email',
            body: {
              'order_id': order.id,
              'to_email': cleanEmail,
              'outlet_name': settings.outletName,
              'outlet_address': 'COFFI Coffee & Kitchen',
              'invoice_number': order.invoiceNumber,
              'queue_number': order.displayQueueNumber,
              'customer_name': order.customerName ?? 'Pelanggan',
              'order_type': order.orderType,
              'payment_method': order.resolvedPaymentMethod,
              'payment_status': paymentStatus,
              'created_at': order.createdAt.toUtc().toIso8601String(),
              'subtotal_amount': order.subtotalAmount,
              'tax_label': order.effectiveTaxLabel,
              'tax_amount': order.taxAmount,
              'total_amount': order.totalAmount,
              'order_notes': order.notes,
              'items': order.items
                  .map(
                    (i) => {
                      'product_name': i.productName,
                      'quantity': i.quantity,
                      'unit_price': i.unitPrice,
                      'subtotal': i.subtotal,
                      'notes': i.notes,
                    },
                  )
                  .toList(),
            },
          )
          .timeout(const Duration(seconds: 20));

      final data = _asMap(response.data);
      final sent = data['sent'] == true;
      final msg =
          data['message']?.toString() ??
          (sent
              ? 'Invoice terkirim ke $cleanEmail'
              : 'Gagal mengirim invoice ke email.');
      return InvoiceEmailResult(sent: sent, message: msg);
    } on FunctionException catch (e) {
      debugPrint('sendInvoiceEmail FunctionException: $e');
      final details = _asMap(e.details);
      return InvoiceEmailResult(
        sent: false,
        message: _extractError(
          details,
          'Edge Function send-invoice-email belum di-deploy atau gagal (${e.status}).',
        ),
      );
    } catch (e) {
      debugPrint('sendInvoiceEmail error: $e');
      return InvoiceEmailResult(
        sent: false,
        message: 'Gagal mengirim email invoice: $e',
      );
    }
  }

  Map<String, dynamic> _asMap(dynamic raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return {};
  }

  String _extractError(Map<String, dynamic> data, String fallback) {
    final err = data['error'] ?? data['message'];
    if (err != null && err.toString().trim().isNotEmpty) {
      return err.toString().trim();
    }
    return fallback;
  }
}
