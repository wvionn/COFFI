import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/order_status.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/widgets/keyboard_inset_padding.dart';
import '../../../models/order_model.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/cart_provider.dart';
import '../../../providers/order_provider.dart';
import '../../../services/midtrans_payment_service.dart';
import '../../../services/store_settings_service.dart';
import '../../../services/supabase_service.dart';
import 'customer_receipt_dialog.dart';

class CustomerPaymentSheet extends StatefulWidget {
  final VoidCallback onOrderSuccess;

  /// Optional: resume an existing pending Midtrans QRIS / VA payment from Orders tab.
  final OrderModel? existingOrder;
  final MidtransChargeResult? existingCharge;

  const CustomerPaymentSheet({
    super.key,
    required this.onOrderSuccess,
    this.existingOrder,
    this.existingCharge,
  });

  static Future<void> show(
    BuildContext context, {
    required VoidCallback onOrderSuccess,
    OrderModel? existingOrder,
    MidtransChargeResult? existingCharge,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => CustomerPaymentSheet(
        onOrderSuccess: onOrderSuccess,
        existingOrder: existingOrder,
        existingCharge: existingCharge,
      ),
    );
  }

  @override
  State<CustomerPaymentSheet> createState() => _CustomerPaymentSheetState();
}

class _CustomerPaymentSheetState extends State<CustomerPaymentSheet>
    with SingleTickerProviderStateMixin {
  String _selectedMethod = 'qris'; // 'qris', 'cash', 'transfer'
  String _selectedBank = 'bca'; // 'bca', 'bni', 'bri', 'mandiri'
  late TextEditingController _nameController;
  late TextEditingController _emailController;
  late TextEditingController _notesController;

  bool _isSubmitting = false;
  String _submittingLabel = 'Menyimpan pesanan...';
  bool _isScanningVisual = false;
  bool _isVerifiedCelebration = false;
  bool _paymentCompleted = false;
  bool _didNotifyOrderSuccess = false;
  String _scanStatusText = 'Menunggu scan QRIS...';

  // Step 2 states: Cash instruction OR Live Midtrans QRIS / VA tracking
  OrderModel? _cashWaitingOrder;
  OrderModel? _activeOrder;
  MidtransChargeResult? _activeCharge;
  String? _chargeError;

  late AnimationController _scanAnimController;
  RealtimeChannel? _paymentChannel;
  Timer? _countdownTimer;
  Timer? _pollTimer;
  int _pollTick = 0;
  Duration _remaining = const Duration(minutes: 15);

  bool get _isChargeExpired =>
      _activeCharge != null &&
      _activeCharge!.expiresAt != null &&
      _remaining == Duration.zero &&
      !_paymentCompleted &&
      !_isVerifiedCelebration;

  static String _sanitizeDefaultName(String? raw) {
    if (raw == null || raw.trim().isEmpty) return '';
    return raw
        .replaceAll(
          RegExp(r'\s*\((Pelanggan|Guest)\)\s*', caseSensitive: false),
          ' ',
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  @override
  void initState() {
    super.initState();
    _scanAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
    final auth = context.read<AuthProvider>();
    final cart = context.read<CartProvider>();
    final fallbackName = _sanitizeDefaultName(auth.currentProfile?.fullName);
    final rawEmail = (auth.currentProfile?.email ?? '').trim();
    final initialEmail = rawEmail.toLowerCase().endsWith('@coffi.com')
        ? ''
        : rawEmail;
    final existingOrderEmail = (widget.existingOrder?.customerEmail ?? '')
        .trim();
    final resolvedExistingEmail =
        existingOrderEmail.toLowerCase().endsWith('@coffi.com')
        ? ''
        : existingOrderEmail;

    _nameController = TextEditingController(
      text:
          widget.existingOrder?.customerName ??
          (cart.customerName.isNotEmpty
              ? _sanitizeDefaultName(cart.customerName)
              : fallbackName),
    );
    _emailController = TextEditingController(
      text: resolvedExistingEmail.isNotEmpty
          ? resolvedExistingEmail
          : initialEmail,
    );
    _notesController = TextEditingController(
      text: widget.existingOrder?.notes ?? cart.generalNotes,
    );

    if (widget.existingOrder != null && widget.existingCharge != null) {
      _activeOrder = widget.existingOrder;
      _selectedMethod = widget.existingOrder!.resolvedPaymentMethod;
      final existingCharge = widget.existingCharge!;
      if (_hasValidChargePayload(existingCharge)) {
        _activeCharge = existingCharge;
        _chargeError = null;
        _startLiveTracking(widget.existingOrder!, existingCharge);
      } else {
        _activeCharge = null;
        _chargeError =
            existingCharge.errorMessage ??
            _missingPayloadMessage(existingCharge);
      }
    }
  }

  bool _isTransferMethodOrCharge([MidtransChargeResult? charge]) {
    final type = (charge?.paymentType ?? '').trim().toLowerCase();
    return _selectedMethod == 'transfer' ||
        type == 'transfer' ||
        type == 'bank_transfer' ||
        type == 'echannel';
  }

  bool _hasValidChargePayload(MidtransChargeResult? charge) {
    if (charge == null || !charge.success) return false;
    if (_isTransferMethodOrCharge(charge)) {
      return (charge.vaNumber ?? '').trim().isNotEmpty;
    }
    final qrString = (charge.qrString ?? '').trim();
    final qrUrl = (charge.qrUrl ?? '').trim();
    return qrString.isNotEmpty || qrUrl.isNotEmpty;
  }

  String _missingPayloadMessage([MidtransChargeResult? charge]) {
    if (_isTransferMethodOrCharge(charge)) {
      return 'Nomor Virtual Account belum diterima dari server. Silakan coba generate ulang.';
    }
    return 'Kode QRIS belum diterima dari server. Silakan coba generate ulang.';
  }

  @override
  void dispose() {
    _stopTimersAndRealtime();
    _scanAnimController.dispose();
    _nameController.dispose();
    _emailController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  void _notifyOrderSuccessOnce() {
    if (_didNotifyOrderSuccess) return;
    _didNotifyOrderSuccess = true;
    widget.onOrderSuccess();
  }

  void _stopTimersAndRealtime() {
    _countdownTimer?.cancel();
    _countdownTimer = null;
    _pollTimer?.cancel();
    _pollTimer = null;
    _scanAnimController.stop();
    final ch = _paymentChannel;
    _paymentChannel = null;
    if (ch != null) {
      unawaited(MidtransPaymentService.instance.unsubscribeChannel(ch));
    }
  }

  void _startLiveTracking(OrderModel order, MidtransChargeResult charge) {
    _stopTimersAndRealtime();
    _pollTick = 0;
    _isScanningVisual = false;
    _isVerifiedCelebration = false;
    _scanStatusText = charge.hasVa
        ? 'Menunggu pembayaran Virtual Account...'
        : 'Menunggu scan pembayaran QRIS...';
    _scanAnimController.repeat(reverse: true);

    void updateRemaining() {
      if (!mounted) return;
      final expiry = charge.expiresAt;
      if (expiry == null) {
        if (_remaining != const Duration(minutes: 15)) {
          setState(() => _remaining = const Duration(minutes: 15));
        }
        return;
      }
      final diff = expiry.difference(DateTime.now());
      if (diff <= Duration.zero) {
        _countdownTimer?.cancel();
        _countdownTimer = null;
        _scanAnimController.stop();
        if (_remaining != Duration.zero || _isScanningVisual) {
          setState(() {
            _remaining = Duration.zero;
            _isScanningVisual = false;
            _scanStatusText = 'Waktu pembayaran kedaluwarsa';
          });
        }
        return;
      }
      setState(() {
        _remaining = diff;
      });
    }

    updateRemaining();
    _countdownTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => updateRemaining(),
    );

    // 1. Realtime listener on Supabase `payments` row (settles immediately when paid)
    _paymentChannel = MidtransPaymentService.instance.subscribeToPayment(
      order.id,
      onPaymentUpdated: (record) {
        if (_paymentCompleted) return;
        final status = record['payment_status']?.toString().toLowerCase() ?? '';
        final emailedAt = record['invoice_emailed_at'];
        if (status == 'paid') {
          unawaited(
            _onMidtransPaymentSettled(
              order,
              charge,
              alreadyEmailedByWebhook: emailedAt != null,
            ),
          );
        } else if (status == 'failed') {
          if (!mounted) return;
          _stopTimersAndRealtime();
          setState(() {
            _chargeError =
                'Pembayaran dibatalkan atau kedaluwarsa. Silakan buat QRIS baru.';
          });
        }
      },
    );

    // 2. Fast DB poll every 3s (backup for webhook/camera scan) + Midtrans Core API check every 9s
    _pollTimer = Timer.periodic(const Duration(seconds: 3), (_) async {
      if (!mounted || _paymentCompleted) return;
      _pollTick++;

      // Lightweight direct check on Supabase `payments` row
      final row = await MidtransPaymentService.instance.fetchPaymentRow(
        order.id,
      );
      if (!mounted || _paymentCompleted) return;
      final dbStatus = row?['payment_status']?.toString().toLowerCase() ?? '';
      if (dbStatus == 'paid') {
        await _onMidtransPaymentSettled(
          order,
          charge,
          alreadyEmailedByWebhook: row?['invoice_emailed_at'] != null,
        );
        return;
      } else if (dbStatus == 'failed') {
        _stopTimersAndRealtime();
        setState(() {
          _chargeError =
              'Transaksi kedaluwarsa atau dibatalkan. Silakan buat ulang.';
        });
        return;
      }

      // Check `orders.status` in case order was cancelled or manually moved to kitchen
      try {
        final orderCheck = await SupabaseService.instance.client
            .from('orders')
            .select('status')
            .eq('id', order.id)
            .limit(1);
        if (!mounted || _paymentCompleted) return;
        if (orderCheck.isNotEmpty) {
          final liveOrderStatus = OrderStatuses.normalize(
            orderCheck.first['status']?.toString(),
          );
          if (liveOrderStatus == OrderStatuses.cancelled) {
            _stopTimersAndRealtime();
            setState(() {
              _chargeError = 'Pesanan ditolak atau dibatalkan oleh kasir.';
            });
            return;
          }
          if (liveOrderStatus != OrderStatuses.waitingValidation) {
            await _onMidtransPaymentSettled(
              order,
              charge,
              alreadyEmailedByWebhook: row?['invoice_emailed_at'] != null,
            );
            return;
          }
        }
      } catch (_) {}

      // Every 3rd tick (~9s), reconcile live Midtrans Core API status while still pending
      if (_pollTick % 3 == 0 && charge.midtransOrderId != null) {
        final status = await MidtransPaymentService.instance.checkStatus(
          orderId: order.id,
          midtransOrderId: charge.midtransOrderId!,
          customerEmail: _emailController.text.trim(),
        );
        if (!mounted || _paymentCompleted) return;
        if (status.isPaid) {
          await _onMidtransPaymentSettled(
            order,
            charge,
            alreadyEmailedByWebhook: status.emailSent,
            emailMessage: status.emailMessage,
          );
          return;
        } else if (status.isFailed) {
          _stopTimersAndRealtime();
          setState(() {
            _chargeError =
                'Transaksi Midtrans kedaluwarsa atau dibatalkan. Silakan buat ulang.';
          });
        }
      }
    });
  }

  Future<void> _onMidtransPaymentSettled(
    OrderModel order,
    MidtransChargeResult charge, {
    bool alreadyEmailedByWebhook = false,
    String? emailMessage,
  }) async {
    if (_paymentCompleted || !mounted) return;
    _paymentCompleted = true;
    _countdownTimer?.cancel();
    _countdownTimer = null;
    _pollTimer?.cancel();
    _pollTimer = null;
    final ch = _paymentChannel;
    _paymentChannel = null;
    if (ch != null) {
      unawaited(MidtransPaymentService.instance.unsubscribeChannel(ch));
    }

    // Show verified celebration briefly before opening E-Receipt dialog
    setState(() {
      _isScanningVisual = false;
      _isVerifiedCelebration = true;
      _scanStatusText = 'Pembayaran lunas! Pesanan langsung masuk dapur...';
    });
    _scanAnimController.stop();

    final controllerEmail = _emailController.text.trim();
    final email = controllerEmail.isNotEmpty
        ? controllerEmail
        : (order.customerEmail ?? '').trim();
    final isUsableEmail =
        email.contains('@') && !email.toLowerCase().endsWith('@coffi.com');
    bool emailSent = alreadyEmailedByWebhook;
    String? finalEmailMsg = emailMessage;

    final celebrationDelay = Future<void>.delayed(
      const Duration(milliseconds: 650),
    );

    final settledOrder = order.copyWith(
      status: OrderStatuses.pending,
      paymentStatus: 'paid',
      paidAt: order.paidAt ?? DateTime.now(),
    );

    // Fallback: verify invoice_emailed_at in DB if webhook may have lagged behind Realtime
    if (!emailSent && isUsableEmail) {
      if (emailMessage == null) {
        await Future<void>.delayed(const Duration(milliseconds: 900));
      }
      final freshPay = await MidtransPaymentService.instance.fetchPaymentRow(
        order.id,
      );
      if (freshPay?['invoice_emailed_at'] != null) {
        emailSent = true;
        finalEmailMsg = 'Invoice terkirim ke $email';
      } else {
        final res = await MidtransPaymentService.instance.sendInvoiceEmail(
          order: settledOrder,
          toEmail: email,
          paymentStatus: 'paid',
        );
        emailSent = res.sent;
        finalEmailMsg = res.message;
      }
    }

    await celebrationDelay;
    if (!mounted) return;
    final cart = context.read<CartProvider>();
    final orderProv = context.read<OrderProvider>();
    if (widget.existingOrder == null) {
      cart.clearCart();
    }
    orderProv.markOrderValidatedLocally(order.id);
    unawaited(orderProv.refreshOrders());

    final rootNavigator = Navigator.of(context, rootNavigator: true);
    final hostContext = rootNavigator.context;

    Navigator.pop(context); // Close payment sheet
    _notifyOrderSuccessOnce();

    Future.microtask(() {
      if (!hostContext.mounted) return;
      CustomerReceiptDialog.show(
        hostContext,
        order: settledOrder,
        isPaid: true,
        customerEmail: email.isNotEmpty ? email : order.customerEmail,
        referenceNumber: charge.midtransOrderId,
        initialEmailSent: emailSent,
        initialEmailMessage: finalEmailMsg,
      );
    });
  }

  Future<void> _retryMidtransCharge() async {
    final order = _activeOrder;
    if (order == null || _isSubmitting) return;
    _stopTimersAndRealtime();
    setState(() {
      _isSubmitting = true;
      _submittingLabel = _selectedMethod == 'transfer'
          ? 'Membuat Virtual Account...'
          : 'Membuat kode QRIS...';
      _chargeError = null;
    });

    try {
      await SupabaseService.instance.ensureOrderSynced(order);

      final charge = await MidtransPaymentService.instance.createCharge(
        order: order,
        paymentType: _selectedMethod,
        bank: _selectedBank,
        customerEmail: _emailController.text.trim(),
      );

      if (!mounted) return;
      final txStatus = charge.transactionStatus.trim().toLowerCase();
      if (charge.success &&
          (txStatus == 'settlement' || txStatus == 'capture')) {
        setState(() {
          _activeCharge = charge;
          _chargeError = null;
        });
        await _onMidtransPaymentSettled(order, charge);
        return;
      }

      if (charge.success && _hasValidChargePayload(charge)) {
        setState(() {
          _activeCharge = charge;
          _chargeError = null;
        });
        _startLiveTracking(order, charge);
      } else {
        setState(() {
          _activeCharge = null;
          _chargeError = charge.errorMessage ?? _missingPayloadMessage(charge);
        });
      }
    } on TimeoutException {
      if (!mounted) return;
      setState(() {
        _activeCharge = null;
        _chargeError =
            'Koneksi ke server timeout. Pastikan internet aktif lalu coba generate ulang.';
      });
    } on StateError catch (e) {
      if (!mounted) return;
      setState(() {
        _activeCharge = null;
        _chargeError = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _activeCharge = null;
        _chargeError = 'Gagal membuat pembayaran Midtrans: $e';
      });
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  Future<void> _handleConfirmPayment() async {
    final cart = context.read<CartProvider>();
    final auth = context.read<AuthProvider>();
    final orderProv = context.read<OrderProvider>();

    if (cart.items.isEmpty) return;
    FocusManager.instance.primaryFocus?.unfocus();

    final cleanEmail = _emailController.text.trim();
    if (cleanEmail.isNotEmpty && !cleanEmail.contains('@')) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Format email penerima invoice tidak valid.'),
          backgroundColor: AppColors.berryRed,
        ),
      );
      return;
    }

    setState(() {
      _isSubmitting = true;
      _submittingLabel = 'Menyimpan pesanan...';
      _chargeError = null;
    });

    final fallbackCustomer = _sanitizeDefaultName(
      auth.currentProfile?.fullName,
    );
    cart.setCustomerName(_nameController.text.trim());
    cart.setGeneralNotes(_notesController.text.trim());

    final isDigitalMethod =
        _selectedMethod == 'qris' || _selectedMethod == 'transfer';
    final isDigitalMidtrans =
    isDigitalMethod &&
        (SupabaseService.instance.isConnected ||
            await SupabaseService.instance.ensureConnected());
    if (!mounted) return;

    final order = await orderProv.checkout(
      orderType: cart.orderType,
      tableId: null,
      tableNumber: null,
      customerId:
          auth.currentProfile?.id ?? SupabaseService.instance.currentAuthUserId,
      customerName: cart.customerName.isNotEmpty
          ? cart.customerName
          : (fallbackCustomer.isNotEmpty ? fallbackCustomer : 'Pelanggan'),
      customerEmail: cleanEmail.isNotEmpty ? cleanEmail : null,
      customerPhone: cart.customerPhone,
      deliveryAddress: cart.deliveryAddress,
      cashierId: null,
      cashierName: 'Self-Order (Pelanggan)',
      items: cart.items,
      paymentMethod: _selectedMethod,
      amountPaid: cart.totalAmount,
      changeAmount: 0,
      generalNotes: cart.generalNotes,
      initialStatus: OrderStatuses.waitingValidation,
      initialPaymentStatus: 'pending',
      awaitRemotePush: isDigitalMidtrans,
    );

    if (!mounted) return;

    if (order == null) {
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            orderProv.errorMessage ??
                'Gagal membuat pesanan. Silakan coba lagi.',
          ),
          backgroundColor: AppColors.berryRed,
        ),
      );
      return;
    }

    // Online QRIS or Bank Transfer -> Request real Midtrans Core API QRIS/VA!
    if (isDigitalMidtrans) {
      setState(() {
        _submittingLabel = _selectedMethod == 'transfer'
            ? 'Membuat Virtual Account...'
            : 'Membuat kode QRIS...';
      });

      final charge = await MidtransPaymentService.instance.createCharge(
        order: order,
        paymentType: _selectedMethod,
        bank: _selectedBank,
        customerEmail: cleanEmail,
      );

      if (!mounted) return;

      cart.clearCart();
      final txStatus = charge.transactionStatus.trim().toLowerCase();
      if (charge.success &&
          (txStatus == 'settlement' || txStatus == 'capture')) {
        setState(() {
          _isSubmitting = false;
          _activeOrder = order;
          _activeCharge = charge;
          _chargeError = null;
        });
        await _onMidtransPaymentSettled(order, charge);
        return;
      }

      final hasPayload = _hasValidChargePayload(charge);
      setState(() {
        _isSubmitting = false;
        _activeOrder = order;
        if (charge.success && hasPayload) {
          _activeCharge = charge;
          _chargeError = null;
        } else {
          _activeCharge = null;
          _chargeError = charge.errorMessage ?? _missingPayloadMessage(charge);
        }
      });

      if (charge.success && hasPayload) {
        _startLiveTracking(order, charge);
      }
      return;
    }

    // Cash at Counter: keep status = menunggu_validasi & payment_status = pending
    // without dispatching any invoice email before cashier receives cash.
    if (!mounted) return;
    cart.clearCart();
    if (_selectedMethod == 'cash') {
      setState(() {
        _isSubmitting = false;
        _cashWaitingOrder = order;
      });
      return;
    }

    // Offline / non-cash fallback when Supabase is disconnected
    setState(() => _isSubmitting = false);
    Navigator.pop(context);
    _notifyOrderSuccessOnce();
  }

  void _closeAndNavigateToOrders() {
    FocusManager.instance.primaryFocus?.unfocus();
    _stopTimersAndRealtime();
    Navigator.pop(context);
    _notifyOrderSuccessOnce();
  }

  String _formatCountdown(Duration d) {
    final mins = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final secs = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  @override
  Widget build(BuildContext context) {
    final cart = context.watch<CartProvider>();
    final screenHeight = MediaQuery.sizeOf(context).height;

    final isCashInstructionStep = _cashWaitingOrder != null;
    final isLiveMidtransStep = _activeOrder != null;
    final shouldNotifyOnDismiss =
        isCashInstructionStep ||
        (isLiveMidtransStep && widget.existingOrder == null);
    final displayTotal =
        _cashWaitingOrder?.totalAmount ??
        _activeOrder?.totalAmount ??
        cart.totalAmount;

    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && shouldNotifyOnDismiss) {
          _notifyOrderSuccessOnce();
        }
      },
      child: KeyboardInsetPadding(
        child: Container(
          constraints: BoxConstraints(maxHeight: screenHeight * 0.92),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Drag Handle
              Center(
                child: Container(
                  margin: const EdgeInsets.only(top: 12, bottom: 8),
                  width: 44,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFFE5E7EB),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),

              // Header
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 6, 12, 14),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isCashInstructionStep
                                ? 'Pembayaran Tunai di Kasir'
                                : isLiveMidtransStep
                                ? (_selectedMethod == 'transfer'
                                      ? 'Pembayaran Virtual Account'
                                      : 'Scan QRIS Pembayaran')
                                : 'Pilih Metode Pembayaran',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: AppColors.figmaCoffee,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            'Total Pembayaran: ${formatRupiah(displayTotal)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Tutup',
                      icon: const Icon(
                        Icons.close_rounded,
                        color: AppColors.figmaCoffee,
                      ),
                      onPressed: () {
                        FocusManager.instance.primaryFocus?.unfocus();
                        if (shouldNotifyOnDismiss) {
                          _closeAndNavigateToOrders();
                        } else {
                          Navigator.pop(context);
                        }
                      },
                    ),
                  ],
                ),
              ),

              const Divider(height: 1, color: Color(0xFFEADBCE)),

              // Body
              if (isCashInstructionStep)
                _buildCashInstructionBody(_cashWaitingOrder!)
              else if (isLiveMidtransStep)
                _buildLiveMidtransBody()
              else
                _buildMethodSelectionBody(),

              // Sticky Footer
              if (isCashInstructionStep)
                _buildCashInstructionFooter()
              else if (isLiveMidtransStep)
                _buildLiveMidtransFooter()
              else
                _buildMethodSelectionFooter(cart),
            ],
          ),
        ),
      ),
    );
  }

  // =========================================================================
  // STEP 1: PAYMENT METHOD SELECTION + CUSTOMER INFO & EMAIL INPUT
  // =========================================================================

  Widget _buildMethodSelectionBody() {
    return Flexible(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        physics: const BouncingScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 1. QRIS Radio Card
            _buildPaymentCard(
              id: 'qris',
              title: 'QRIS',
              subtitle: 'GoPay, OVO, Dana, ShopeePay, BCA, Mandiri',
              icon: Icons.qr_code_scanner_rounded,
            ),

            const SizedBox(height: 10),

            // 2. Cash at Counter
            _buildPaymentCard(
              id: 'cash',
              title: 'Bayar Tunai di Kasir',
              subtitle: 'Lakukan pembayaran langsung di counter kasir',
              icon: Icons.point_of_sale_rounded,
            ),

            const SizedBox(height: 10),

            // 3. Bank Transfer VA
            _buildPaymentCard(
              id: 'transfer',
              title: 'Transfer Bank',
              subtitle: 'BCA, Mandiri, BNI, BRI Virtual Account',
              icon: Icons.account_balance_rounded,
            ),

            // Bank selector chips shown immediately when Transfer Bank is selected
            AnimatedCrossFade(
              duration: const Duration(milliseconds: 200),
              crossFadeState: _selectedMethod == 'transfer'
                  ? CrossFadeState.showFirst
                  : CrossFadeState.showSecond,
              firstChild: _buildBankSelectorPanel(),
              secondChild: const SizedBox.shrink(),
            ),

            const SizedBox(height: 20),

            // Customer Info Section
            Text(
              'INFORMASI PEMESAN & INVOICE EMAIL',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.8,
                color: const Color(0xFFA18A7B),
              ),
            ),
            const SizedBox(height: 10),

            TextField(
              controller: _nameController,
              decoration: _inputDecoration(
                label: 'Nama Pemesan',
                hint: 'Masukkan nama Anda',
                icon: Icons.person_outline_rounded,
              ),
            ),

            const SizedBox(height: 12),

            TextField(
              controller: _emailController,
              keyboardType: TextInputType.emailAddress,
              decoration: _inputDecoration(
                label: 'Email Penerima Invoice',
                hint: 'contoh: kamu@gmail.com',
                icon: Icons.email_outlined,
              ),
            ),

            const SizedBox(height: 12),

            TextField(
              controller: _notesController,
              maxLines: 2,
              minLines: 1,
              decoration: _inputDecoration(
                label: 'Catatan Pesanan (Opsional)',
                hint: 'Contoh: Jangan terlalu manis, pisah es...',
                icon: Icons.note_alt_outlined,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBankSelectorPanel() {
    const banks = [
      ('bca', 'BCA VA'),
      ('bni', 'BNI VA'),
      ('bri', 'BRI VA'),
      ('mandiri', 'Mandiri Bill'),
    ];

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFAF6F2),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFEADBCE)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Pilih Bank Virtual Account (Midtrans):',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: AppColors.figmaCoffee,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: banks.map((b) {
              final selected = _selectedBank == b.$1;
              return ChoiceChip(
                label: Text(
                  b.$2,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: selected ? Colors.white : AppColors.figmaCoffee,
                  ),
                ),
                selected: selected,
                selectedColor: AppColors.figmaCoffee,
                backgroundColor: Colors.white,
                side: BorderSide(
                  color: selected
                      ? AppColors.figmaCoffee
                      : const Color(0xFFD6C2B2),
                ),
                onSelected: (_) => setState(() => _selectedBank = b.$1),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildMethodSelectionFooter(CartProvider cart) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(
          top: BorderSide(
            color: const Color(0xFFEADBCE).withOpacity(0.75),
            width: 1,
          ),
        ),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          width: double.infinity,
          height: 52,
          child: ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.figmaCoffee,
              foregroundColor: Colors.white,
              disabledBackgroundColor: const Color(0xFF6E5245),
              disabledForegroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
            ),
            onPressed: _isSubmitting ? null : _handleConfirmPayment,
            child: _isSubmitting
                ? Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Text(
                          _submittingLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  )
                : FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      'Konfirmasi & Buat Pesanan • ${formatRupiah(cart.totalAmount)}',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.2,
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  // =========================================================================
  // STEP 2A: CASH AT COUNTER QUEUE NUMBER & PAYMENT INSTRUCTIONS
  // =========================================================================

  Widget _buildCashInstructionBody(OrderModel order) {
    final outletName = StoreSettingsService.instance.outletName;
    final cleanEmail = _emailController.text.trim();
    final hasUsableEmail =
        cleanEmail.contains('@') &&
        !cleanEmail.toLowerCase().endsWith('@coffi.com');

    return Flexible(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
        physics: const BouncingScrollPhysics(),
        child: Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: const Color(0xFFFAF6F2),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: const Color(0xFFEADBCE), width: 1.2),
              ),
              child: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEF3C7),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.payments_outlined,
                          size: 15,
                          color: Color(0xFF92400E),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'MENUNGGU BAYAR DI KASIR',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.5,
                            color: const Color(0xFF92400E),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'NOMOR ANTREAN',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.9,
                      color: AppColors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    order.displayQueueNumber,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 38,
                      fontWeight: FontWeight.w900,
                      color: AppColors.figmaCoffee,
                      height: 1.05,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '${order.invoiceNumber} • $outletName',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Tagihan Tunai: ${formatRupiah(order.totalAmount)}',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: AppColors.espressoDark,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFFEADBCE)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Instruksi Pembayaran di Kasir',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      color: AppColors.figmaCoffee,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _buildCashInstructionStep(
                    stepNumber: '1',
                    title:
                        'Tunjukkan nomor antrean ${order.displayQueueNumber}',
                    subtitle:
                        'Sebutkan nomor antrean atau nama pemesan Anda ke kasir di counter.',
                  ),
                  const SizedBox(height: 10),
                  _buildCashInstructionStep(
                    stepNumber: '2',
                    title:
                        'Bayar tunai sebesar ${formatRupiah(order.totalAmount)}',
                    subtitle:
                        'Pesanan baru masuk antrean dapur setelah pembayaran diterima kasir.',
                  ),
                  const SizedBox(height: 10),
                  _buildCashInstructionStep(
                    stepNumber: '3',
                    title: 'E-Receipt & invoice LUNAS aktif otomatis',
                    subtitle:
                        'Setelah kasir mengonfirmasi pembayaran, tombol Lihat E-Receipt aktif di tab Pesanan.',
                  ),
                  if (hasUsableEmail) ...[
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFAF6F2),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFEADBCE)),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            Icons.mail_outline_rounded,
                            size: 16,
                            color: AppColors.figmaCoffee,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Invoice LUNAS akan dikirim ke $cleanEmail setelah kasir menerima pembayaran.',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 11.5,
                                height: 1.4,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCashInstructionStep({
    required String stepNumber,
    required String title,
    required String subtitle,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 24,
          height: 24,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: AppColors.figmaCoffee,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            stepNumber,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: Colors.white,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.espressoDark,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 11.5,
                  height: 1.4,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCashInstructionFooter() {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(
          top: BorderSide(
            color: const Color(0xFFEADBCE).withOpacity(0.75),
            width: 1,
          ),
        ),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          width: double.infinity,
          height: 50,
          child: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.figmaCoffee,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            onPressed: _closeAndNavigateToOrders,
            icon: const Icon(Icons.receipt_long_rounded, size: 18),
            label: Text(
              'Lihat Status Pesanan',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 14,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ),
      ),
    );
  }

  // =========================================================================
  // STEP 2B: LIVE MIDTRANS CORE API QRIS / VA DISPLAY + REALTIME POLLING
  // =========================================================================

  Widget _buildLiveMidtransBody() {
    final order = _activeOrder!;
    final charge = _activeCharge;
    final outletName = StoreSettingsService.instance.outletName;

    return Flexible(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
        physics: const BouncingScrollPhysics(),
        child: Column(
          children: [
            // Order & Countdown Header Card
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFFAF6F2),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFEADBCE)),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.figmaCoffee,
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
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          order.invoiceNumber,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: AppColors.figmaCoffee,
                          ),
                        ),
                        Text(
                          outletName,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11.5,
                            color: const Color(0xFF8C7769),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!_isSubmitting &&
                      _chargeError == null &&
                      _hasValidChargePayload(charge))
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: (_isChargeExpired || _remaining.inSeconds <= 60)
                            ? const Color(0xFFFEE2E2)
                            : const Color(0xFFFEF3C7),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _isChargeExpired
                                ? Icons.timer_off_outlined
                                : Icons.timer_outlined,
                            size: 14,
                            color:
                                (_isChargeExpired || _remaining.inSeconds <= 60)
                                ? AppColors.berryRed
                                : const Color(0xFF92400E),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            _isChargeExpired
                                ? 'Kedaluwarsa'
                                : _formatCountdown(_remaining),
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color:
                                  (_isChargeExpired ||
                                      _remaining.inSeconds <= 60)
                                  ? AppColors.berryRed
                                  : const Color(0xFF92400E),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),

            const SizedBox(height: 16),

            // Midtrans Loading / Error / QRIS / VA display (never leaves middle blank)
            if (_isSubmitting) ...[
              _buildMidtransLoadingCard(),
            ] else if (_chargeError != null ||
                !_hasValidChargePayload(charge)) ...[
              _buildMidtransErrorCard(
                _chargeError ?? _missingPayloadMessage(charge),
              ),
            ] else if (charge != null && _isTransferMethodOrCharge(charge)) ...[
              // Live Midtrans Virtual Account Display
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: const Color(0xFFFAF6F2),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: _isScanningVisual || _isVerifiedCelebration
                        ? AppColors.matchaGreen
                        : const Color(0xFFEADBCE),
                    width: 1.5,
                  ),
                ),
                child: Column(
                  children: [
                    Text(
                      'VIRTUAL ACCOUNT ${charge.bankName ?? _selectedBank.toUpperCase()}',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.7,
                        color: AppColors.figmaCoffee,
                      ),
                    ),
                    const SizedBox(height: 10),
                    SelectableText(
                      charge.vaNumber!,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.4,
                        color: AppColors.figmaCoffee,
                      ),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: () async {
                        await Clipboard.setData(
                          ClipboardData(text: charge.vaNumber!),
                        );
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Nomor Virtual Account berhasil disalin.',
                            ),
                            backgroundColor: AppColors.figmaCoffee,
                          ),
                        );
                      },
                      icon: const Icon(Icons.copy_rounded, size: 16),
                      label: const Text('Salin Nomor VA'),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      charge.isSandbox
                          ? 'Salin Nomor VA di atas lalu bayar lewat simulator.sandbox.midtrans.com untuk memicu Webhook resmi Midtrans.'
                          : 'Transfer tepat sebesar ${formatRupiah(charge.grossAmount)}. Status akan otomatis Lunas & invoice langsung dikirim ke email kamu.',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ] else if (charge != null) ...[
              // Live Midtrans QRIS Code Container
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                    color: const Color(0xFFEADBCE),
                    width: 1.5,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.figmaCoffee.withOpacity(0.06),
                      blurRadius: 16,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.figmaCoffee,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            'QRIS • MIDTRANS',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w900,
                              color: Colors.white,
                              letterSpacing: 0.7,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // Interactive QRIS code with animated scanner corners, sweeping laser & camera scan-to-pay
                    _buildInteractiveQrScannerBox(charge),

                    const SizedBox(height: 16),

                    Text(
                      formatRupiah(charge.grossAmount),
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                        color: AppColors.figmaCoffee,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      charge.isSandbox
                          ? 'Scan QRIS di atas dengan GoPay, OVO, Dana, ShopeePay, atau Mobile Banking. E-Receipt & email invoice LUNAS terbuka otomatis setelah lunas.'
                          : 'Scan QRIS di atas dengan GoPay, OVO, Dana, ShopeePay, atau Mobile Banking. E-Receipt & email invoice LUNAS terbuka otomatis setelah lunas.',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11.5,
                        height: 1.45,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    if (charge.isSandbox &&
                        (charge.qrUrl ?? '').trim().isNotEmpty &&
                        !_isChargeExpired) ...[
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.figmaCoffee,
                          side: const BorderSide(color: Color(0xFFD6C2B2)),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: () async {
                          await Clipboard.setData(
                            ClipboardData(text: charge.qrUrl!),
                          );
                          if (!mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'URL QR Midtrans disalin! Tempel di simulator.sandbox.midtrans.com/v2/qris/index → Scan QR → Pay.',
                              ),
                              backgroundColor: AppColors.figmaCoffee,
                              duration: Duration(seconds: 4),
                            ),
                          );
                        },
                        icon: const Icon(Icons.copy_rounded, size: 15),
                        label: Text(
                          'Salin URL QR (Simulator Resmi Midtrans)',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],

            if (_emailController.text.trim().contains('@')) ...[
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(
                    Icons.mail_outline_rounded,
                    size: 15,
                    color: Color(0xFF8C7769),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      'Invoice otomatis dikirim ke: ${_emailController.text.trim()}',
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF8C7769),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildMidtransLoadingCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 34),
      decoration: BoxDecoration(
        color: const Color(0xFFFAF6F2),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFEADBCE), width: 1.4),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(
            width: 34,
            height: 34,
            child: CircularProgressIndicator(
              strokeWidth: 3,
              color: AppColors.figmaCoffee,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            _submittingLabel,
            textAlign: TextAlign.center,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 14.5,
              fontWeight: FontWeight.w800,
              color: AppColors.figmaCoffee,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Menghubungkan ke Midtrans, mohon tunggu sebentar...',
            textAlign: TextAlign.center,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12,
              height: 1.4,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMidtransErrorCard(String errorMessage) {
    final isTransfer = _isTransferMethodOrCharge();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF2F2),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFFECACA)),
      ),
      child: Column(
        children: [
          const Icon(
            Icons.warning_amber_rounded,
            size: 38,
            color: AppColors.berryRed,
          ),
          const SizedBox(height: 8),
          Text(
            isTransfer
                ? 'Virtual Account Midtrans Gagal Dimuat'
                : 'QRIS Midtrans Belum Aktif / Gagal Dimuat',
            textAlign: TextAlign.center,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: AppColors.berryRed,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            errorMessage,
            textAlign: TextAlign.center,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12,
              height: 1.45,
              color: const Color(0xFF7F1D1D),
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 44,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.figmaCoffee,
                backgroundColor: Colors.white,
                side: const BorderSide(color: Color(0xFFD6C2B2)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: _isSubmitting ? null : _retryMidtransCharge,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: Text(
                'Coba Generate Ulang',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInteractiveQrScannerBox(MidtransChargeResult charge) {
    // Always render 100% genuine Midtrans EMVCo qr_string (never a fake GitHub redirect!)
    final qrData = (charge.qrString ?? '').trim();
    final qrUrl = (charge.qrUrl ?? '').trim();

    final isExpired = _isChargeExpired;
    final frameColor = isExpired
        ? AppColors.berryRed
        : (_isScanningVisual || _isVerifiedCelebration)
        ? AppColors.matchaGreen
        : AppColors.figmaCoffee;

    const double boxSize = 236;
    const double qrSize = 204;

    return SizedBox(
      width: boxSize,
      height: boxSize,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Clean white QR container (dimmed when expired so stale QR cannot be scanned)
          Container(
            width: boxSize - 10,
            height: boxSize - 10,
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: isExpired
                    ? const Color(0xFFFECACA)
                    : _isVerifiedCelebration
                    ? AppColors.matchaGreen
                    : const Color(0xFFEADBCE),
                width: (_isVerifiedCelebration || isExpired) ? 2 : 1,
              ),
            ),
            child: Opacity(
              opacity: isExpired ? 0.14 : 1.0,
              child: qrData.isNotEmpty
                  ? RepaintBoundary(
                      child: QrImageView(
                        data: qrData,
                        version: QrVersions.auto,
                        size: qrSize,
                        backgroundColor: Colors.white,
                      ),
                    )
                  : (qrUrl.isNotEmpty
                        ? ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: Image.network(
                              qrUrl,
                              width: qrSize,
                              height: qrSize,
                              fit: BoxFit.contain,
                              loadingBuilder: (context, child, progress) {
                                if (progress == null) return child;
                                return const Center(
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.5,
                                    color: AppColors.figmaCoffee,
                                  ),
                                );
                              },
                              errorBuilder: (_, __, ___) => Center(
                                child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Text(
                                    'Gagal memuat gambar QRIS.\nTekan Coba Generate Ulang.',
                                    textAlign: TextAlign.center,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.berryRed,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          )
                        : const SizedBox.shrink()),
            ),
          ),

          // Minimalist scanner corner brackets
          IgnorePointer(
            child: CustomPaint(
              size: const Size(boxSize, boxSize),
              painter: _QrScannerCornerPainter(color: frameColor),
            ),
          ),

          // Sweeping laser scan animation when scanning/verifying
          if (_isScanningVisual && !_isVerifiedCelebration)
            IgnorePointer(
              child: RepaintBoundary(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: SizedBox(
                    width: boxSize - 16,
                    height: boxSize - 16,
                    child: AnimatedBuilder(
                      animation: _scanAnimController,
                      builder: (context, _) {
                        final pos = _scanAnimController.value;
                        final topOffset = pos * (boxSize - 56);
                        return Stack(
                          children: [
                            Positioned(
                              top: topOffset,
                              left: 0,
                              right: 0,
                              child: Container(
                                height: 40,
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      AppColors.matchaGreen.withOpacity(0.0),
                                      AppColors.matchaGreen.withOpacity(0.24),
                                      AppColors.matchaGreen.withOpacity(0.0),
                                    ],
                                  ),
                                ),
                                child: Center(
                                  child: Container(
                                    height: 3,
                                    margin: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppColors.matchaGreen,
                                      borderRadius: BorderRadius.circular(99),
                                      boxShadow: [
                                        BoxShadow(
                                          color: AppColors.matchaGreen
                                              .withOpacity(0.65),
                                          blurRadius: 10,
                                          spreadRadius: 1,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),

          // Locked expired QR overlay with 1-tap regenerate action
          if (isExpired && !_isVerifiedCelebration)
            Container(
              width: boxSize - 14,
              height: boxSize - 14,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.92),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: const BoxDecoration(
                      color: Color(0xFFFEE2E2),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.timer_off_rounded,
                      color: AppColors.berryRed,
                      size: 26,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'QRIS Kedaluwarsa',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 14,
                      fontWeight: FontWeight.w900,
                      color: AppColors.berryRed,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Batas waktu 15 menit habis.\nBuat kode baru untuk membayar.',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 11,
                      height: 1.35,
                      color: const Color(0xFF7F1D1D),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 36,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.figmaCoffee,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: _isSubmitting ? null : _retryMidtransCharge,
                      icon: _isSubmitting
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.refresh_rounded, size: 16),
                      label: Text(
                        _isSubmitting ? 'Memuat...' : 'Buat QRIS Baru',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

          // Brief verified green checkmark overlay upon settlement
          if (_isVerifiedCelebration)
            IgnorePointer(
              child: Container(
                width: boxSize - 10,
                height: boxSize - 10,
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.88),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 68,
                      height: 68,
                      decoration: const BoxDecoration(
                        color: AppColors.matchaGreen,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.check_rounded,
                        color: Colors.white,
                        size: 40,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Pembayaran Lunas!',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                        color: AppColors.matchaGreen,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildLiveMidtransFooter() {
    final isSettled = _isVerifiedCelebration;
    final isScanning = _isScanningVisual && !isSettled;
    final hasValidCharge = _hasValidChargePayload(_activeCharge);

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(
          top: BorderSide(
            color: const Color(0xFFEADBCE).withOpacity(0.75),
            width: 1,
          ),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_isSubmitting)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 13,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFFAF6F2),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFFEADBCE)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        color: AppColors.figmaCoffee,
                        strokeWidth: 2.2,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        _submittingLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: AppColors.figmaCoffee,
                        ),
                      ),
                    ),
                  ],
                ),
              )
            else if (_chargeError != null || !hasValidCharge)
              SizedBox(
                width: double.infinity,
                height: 48,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.figmaCoffee,
                    side: const BorderSide(
                      color: AppColors.figmaCoffee,
                      width: 1.4,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  onPressed: _closeAndNavigateToOrders,
                  icon: const Icon(Icons.receipt_long_rounded, size: 18),
                  label: Text(
                    'Pantau Pesanan & Bayar Nanti',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              )
            else if (_isChargeExpired)
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.figmaCoffee,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  onPressed: _isSubmitting ? null : _retryMidtransCharge,
                  icon: const Icon(Icons.refresh_rounded, size: 19),
                  label: Text(
                    'Waktu Habis • Buat Kode Pembayaran Baru',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              )
            else
              AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 13,
                ),
                decoration: BoxDecoration(
                  color: isSettled
                      ? AppColors.matchaGreen.withOpacity(0.14)
                      : isScanning
                      ? AppColors.matchaGreen.withOpacity(0.09)
                      : const Color(0xFFFAF6F2),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: (isSettled || isScanning)
                        ? AppColors.matchaGreen.withOpacity(0.45)
                        : const Color(0xFFEADBCE),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (isSettled)
                      const Icon(
                        Icons.check_circle_rounded,
                        size: 19,
                        color: AppColors.matchaGreen,
                      )
                    else if (isScanning)
                      const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          color: AppColors.matchaGreen,
                          strokeWidth: 2.2,
                        ),
                      )
                    else
                      AnimatedBuilder(
                        animation: _scanAnimController,
                        builder: (_, __) {
                          final opacity =
                              0.35 + (_scanAnimController.value * 0.65);
                          return Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: AppColors.matchaGreen.withOpacity(opacity),
                              boxShadow: [
                                BoxShadow(
                                  color: AppColors.matchaGreen.withOpacity(
                                    opacity * 0.45,
                                  ),
                                  blurRadius: 6,
                                  spreadRadius: 1,
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        _scanStatusText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: (isSettled || isScanning)
                              ? AppColors.matchaGreen
                              : AppColors.figmaCoffee,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  InputDecoration _inputDecoration({
    required String label,
    required String hint,
    required IconData icon,
  }) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      prefixIcon: Icon(icon, size: 19, color: const Color(0xFF8C7769)),
      hintStyle: GoogleFonts.plusJakartaSans(
        fontSize: 12,
        color: const Color(0xFFB19A8A),
      ),
      labelStyle: GoogleFonts.plusJakartaSans(
        fontSize: 13,
        color: const Color(0xFF8C7769),
      ),
      filled: true,
      fillColor: const Color(0xFFFAF6F2),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: Color(0xFFEADBCE)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: Color(0xFFEADBCE)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: AppColors.figmaCoffee, width: 1.5),
      ),
    );
  }

  Widget _buildPaymentCard({
    required String id,
    required String title,
    required String subtitle,
    required IconData icon,
  }) {
    final isSelected = _selectedMethod == id;

    return Material(
      color: isSelected ? const Color(0xFFF7EFE9) : Colors.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: () => setState(() => _selectedMethod = id),
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: isSelected
                  ? AppColors.figmaCoffee
                  : const Color(0xFFEADBCE),
              width: isSelected ? 1.8 : 1.2,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: isSelected
                      ? AppColors.figmaCoffee
                      : const Color(0xFFF5ECE4),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  icon,
                  color: isSelected ? Colors.white : AppColors.figmaCoffee,
                  size: 22,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 14,
                        fontWeight: isSelected
                            ? FontWeight.w800
                            : FontWeight.w700,
                        color: AppColors.figmaCoffee,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11.5,
                        color: const Color(0xFF9E8E82),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                width: 20,
                height: 20,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: isSelected
                        ? AppColors.figmaCoffee
                        : const Color(0xFFBFAF9E),
                    width: 2,
                  ),
                  color: isSelected
                      ? AppColors.figmaCoffee
                      : Colors.transparent,
                ),
                child: isSelected
                    ? const Icon(
                        Icons.check_rounded,
                        size: 13,
                        color: Colors.white,
                      )
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QrScannerCornerPainter extends CustomPainter {
  final Color color;

  const _QrScannerCornerPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 3.2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    const double len = 26;
    const double r = 14;
    final w = size.width;
    final h = size.height;

    // Top-left
    final tl = Path()
      ..moveTo(0, len)
      ..lineTo(0, r)
      ..quadraticBezierTo(0, 0, r, 0)
      ..lineTo(len, 0);
    canvas.drawPath(tl, paint);

    // Top-right
    final tr = Path()
      ..moveTo(w - len, 0)
      ..lineTo(w - r, 0)
      ..quadraticBezierTo(w, 0, w, r)
      ..lineTo(w, len);
    canvas.drawPath(tr, paint);

    // Bottom-left
    final bl = Path()
      ..moveTo(0, h - len)
      ..lineTo(0, h - r)
      ..quadraticBezierTo(0, h, r, h)
      ..lineTo(len, h);
    canvas.drawPath(bl, paint);

    // Bottom-right
    final br = Path()
      ..moveTo(w - len, h)
      ..lineTo(w - r, h)
      ..quadraticBezierTo(w, h, w, h - r)
      ..lineTo(w, h - len);
    canvas.drawPath(br, paint);
  }

  @override
  bool shouldRepaint(covariant _QrScannerCornerPainter oldDelegate) =>
      oldDelegate.color != color;
}
