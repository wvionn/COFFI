import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/order_status.dart';
import '../../core/utils/currency_formatter.dart';
import '../../providers/auth_provider.dart';
import '../../providers/cart_provider.dart';
import '../../providers/order_provider.dart';
import '../../services/store_settings_service.dart';
import 'widgets/receipt_dialog.dart';

class PaymentScreen extends StatefulWidget {
  const PaymentScreen({super.key});

  @override
  State<PaymentScreen> createState() => _PaymentScreenState();
}

class _PaymentScreenState extends State<PaymentScreen> {
  String _selectedMethod = 'cash'; // 'cash', 'qris', 'transfer'
  final TextEditingController _cashController = TextEditingController();
  final TextEditingController _refNumberController = TextEditingController();
  double _amountPaid = 0.0;
  bool _isProcessing = false;

  @override
  void initState() {
    super.initState();
    final cart = context.read<CartProvider>();
    _amountPaid = cart.totalAmount.roundToDouble();
    _cashController.text = _amountPaid > 0
        ? CurrencyFormatter.formatNumber(_amountPaid)
        : '';
  }

  @override
  void dispose() {
    _cashController.dispose();
    _refNumberController.dispose();
    super.dispose();
  }

  void _setQuickNominal(double amount) {
    final formatted = CurrencyFormatter.formatNumber(amount);
    setState(() {
      _amountPaid = amount;
      _cashController.value = TextEditingValue(
        text: formatted,
        selection: TextSelection.collapsed(offset: formatted.length),
      );
    });
  }

  void _clearCashInput() {
    setState(() {
      _amountPaid = 0.0;
      _cashController.clear();
    });
  }

  void _showOrderDetailsSheet(CartProvider cart) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _OrderSummarySheet(cart: cart),
    );
  }

  List<double> _buildDynamicQuickCash(double totalBill) {
    const candidates = <double>[
      10000,
      20000,
      30000,
      50000,
      100000,
      150000,
      200000,
      300000,
      500000,
    ];
    final suggestions = candidates
        .where((amount) => amount > totalBill)
        .take(3)
        .toList();
    return suggestions;
  }

  Future<void> _submitPayment(
    BuildContext context,
    CartProvider cart,
    AuthProvider auth,
    OrderProvider orderProvider,
  ) async {
    final totalBill = cart.totalAmount.roundToDouble();
    final changeAmount =
        (_amountPaid.roundToDouble() - totalBill).clamp(0.0, 999999999.0);
    final submittedRef = _selectedMethod == 'transfer'
        ? _refNumberController.text.trim()
        : null;

    setState(() => _isProcessing = true);

    final cashier = auth.currentProfile;
    final order = await orderProvider.checkout(
      orderType: cart.orderType,
      tableId: null,
      tableNumber: null,
      customerName: cart.customerName.isNotEmpty
          ? cart.customerName
          : 'Pelanggan',
      cashierId: cashier?.id,
      cashierName: cashier?.fullName ?? 'Kasir',
      items: cart.items,
      paymentMethod: _selectedMethod,
      amountPaid: _selectedMethod == 'cash' ? _amountPaid : totalBill,
      changeAmount: _selectedMethod == 'cash' ? changeAmount : 0.0,
      referenceNumber:
          (submittedRef != null && submittedRef.isNotEmpty)
              ? submittedRef
              : null,
      generalNotes: cart.generalNotes,
      initialStatus: OrderStatuses.processing,
      initialPaymentStatus: 'paid',
    );

    if (!mounted || !context.mounted) return;
    setState(() => _isProcessing = false);

    if (order != null) {
      final paidAmount = _selectedMethod == 'cash' ? _amountPaid : totalBill;
      final receiptChange = _selectedMethod == 'cash' ? changeAmount : 0.0;
      final paymentNavigator = Navigator.of(context);

      // Clear cart immediately upon confirmed payment so navigating back
      // from the receipt via any path never leaves paid items in the cart.
      cart.resetAll();
      setState(() {
        _amountPaid = 0;
        _cashController.clear();
        _refNumberController.clear();
      });

      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => ReceiptDialog(
          order: order,
          paymentMethod: _selectedMethod,
          amountPaid: paidAmount,
          changeAmount: receiptChange,
          referenceNumber: submittedRef,
          onNewTransaction: () {
            if (paymentNavigator.canPop()) {
              paymentNavigator.pop();
            }
            paymentNavigator.popUntil(
              (route) => route.settings.name != '/kasir-cart',
            );
          },
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            orderProvider.errorMessage ??
                'Gagal menyimpan pesanan! Coba lagi.',
          ),
          backgroundColor: AppColors.berryRed,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final cart = context.watch<CartProvider>();
    final auth = context.watch<AuthProvider>();
    final orderProvider = context.watch<OrderProvider>();

    final totalBill = cart.totalAmount.roundToDouble();
    final changeAmount =
        (_amountPaid.roundToDouble() - totalBill).clamp(0.0, 999999999.0);
    final isCashSufficient =
        _selectedMethod != 'cash' || _amountPaid.roundToDouble() >= totalBill;

    return Scaffold(
      resizeToAvoidBottomInset: true,
      backgroundColor: AppColors.oatMilkFoam,
      appBar: AppBar(title: const Text('PEMBAYARAN KASIR')),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Compact Total Tagihan Card
              _TotalBillCard(
                totalBill: totalBill,
                customerName: cart.customerName.isNotEmpty
                    ? cart.customerName
                    : 'Pelanggan',
                totalItemsCount: cart.totalItemsCount,
                onTapDetails: () => _showOrderDetailsSheet(cart),
              ),

              const SizedBox(height: 16),

              // Payment Methods Segment
              Text(
                'PILIH METODE PEMBAYARAN:',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  _PaymentMethodTile(
                    icon: Icons.payments_rounded,
                    label: 'Tunai',
                    isSelected: _selectedMethod == 'cash',
                    onTap: () => setState(() => _selectedMethod = 'cash'),
                  ),
                  const SizedBox(width: 8),
                  _PaymentMethodTile(
                    icon: Icons.qr_code_scanner_rounded,
                    label: 'QRIS Instan',
                    isSelected: _selectedMethod == 'qris',
                    onTap: () => setState(() => _selectedMethod = 'qris'),
                  ),
                  const SizedBox(width: 8),
                  _PaymentMethodTile(
                    icon: Icons.account_balance_rounded,
                    label: 'Transfer Bank',
                    isSelected: _selectedMethod == 'transfer',
                    onTap: () => setState(() => _selectedMethod = 'transfer'),
                  ),
                ],
              ),

              const SizedBox(height: 14),

              // Method Specific Content
              if (_selectedMethod == 'cash')
                _CashPaymentSection(
                  controller: _cashController,
                  totalBill: totalBill,
                  amountPaid: _amountPaid,
                  changeAmount: changeAmount,
                  quickAmounts: _buildDynamicQuickCash(totalBill),
                  onChanged: (val) {
                    setState(() {
                      _amountPaid = CurrencyFormatter.parse(val);
                    });
                  },
                  onClear: _clearCashInput,
                  onSelectQuickNominal: _setQuickNominal,
                )
              else if (_selectedMethod == 'qris')
                _QrisPaymentSection(totalBill: totalBill)
              else
                _TransferPaymentSection(refController: _refNumberController),

              const SizedBox(height: 18),

              // Submit Button
              SizedBox(
                height: 50,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: isCashSufficient
                        ? AppColors.roastedCoffee
                        : Colors.grey,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: (!isCashSufficient || _isProcessing)
                      ? null
                      : () =>
                            _submitPayment(context, cart, auth, orderProvider),
                  child: _isProcessing
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2.5,
                          ),
                        )
                      : FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            'SELESAIKAN & KIRIM KE DAPUR ➔',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.4,
                            ),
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
}

class _TotalBillCard extends StatelessWidget {
  final double totalBill;
  final String customerName;
  final int totalItemsCount;
  final VoidCallback onTapDetails;

  const _TotalBillCard({
    required this.totalBill,
    required this.customerName,
    required this.totalItemsCount,
    required this.onTapDetails,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 18),
      decoration: BoxDecoration(
        gradient: AppColors.coffeeGradient,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: AppColors.espressoDark.withOpacity(0.18),
            blurRadius: 12,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        children: [
          Text(
            'TOTAL TAGIHAN',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: AppColors.creamLatte,
              letterSpacing: 1,
            ),
          ),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              CurrencyFormatter.format(totalBill),
              style: GoogleFonts.plusJakartaSans(
                fontSize: 28,
                fontWeight: FontWeight.w900,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.18),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.person_rounded,
                      color: AppColors.creamLatte,
                      size: 14,
                    ),
                    const SizedBox(width: 5),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 165),
                      child: Text(
                        'Atas Nama: $customerName',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              TextButton.icon(
                onPressed: onTapDetails,
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.creamLatte,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: const Icon(Icons.receipt_long_rounded, size: 14),
                label: Text(
                  'Lihat Rincian ($totalItemsCount Item)',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    decoration: TextDecoration.underline,
                    decorationColor: AppColors.creamLatte,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PaymentMethodTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  const _PaymentMethodTile({
    required this.icon,
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          height: 82,
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
          decoration: BoxDecoration(
            color: isSelected ? AppColors.roastedCoffee : Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isSelected
                  ? AppColors.roastedCoffee
                  : AppColors.borderSubtle,
              width: isSelected ? 2 : 1,
            ),
            boxShadow: [
              if (isSelected)
                BoxShadow(
                  color: AppColors.roastedCoffee.withOpacity(0.18),
                  blurRadius: 8,
                  offset: const Offset(0, 4),
                ),
            ],
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                color: isSelected ? Colors.white : AppColors.espressoDark,
                size: 24,
              ),
              const SizedBox(height: 5),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    textAlign: TextAlign.center,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: isSelected ? Colors.white : AppColors.textPrimary,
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
}

class _CashPaymentSection extends StatelessWidget {
  final TextEditingController controller;
  final double totalBill;
  final double amountPaid;
  final double changeAmount;
  final List<double> quickAmounts;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;
  final ValueChanged<double> onSelectQuickNominal;

  const _CashPaymentSection({
    required this.controller,
    required this.totalBill,
    required this.amountPaid,
    required this.changeAmount,
    required this.quickAmounts,
    required this.onChanged,
    required this.onClear,
    required this.onSelectQuickNominal,
  });

  @override
  Widget build(BuildContext context) {
    final roundedBill = totalBill.roundToDouble();
    final roundedPaid = amountPaid.roundToDouble();
    final isEnough = roundedPaid >= roundedBill;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Uang Diterima dari Pelanggan:',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: controller,
            keyboardType: TextInputType.number,
            inputFormatters: [ThousandsSeparatorInputFormatter()],
            style: GoogleFonts.plusJakartaSans(
              fontSize: 19,
              fontWeight: FontWeight.w800,
              color: AppColors.espressoDark,
            ),
            onChanged: onChanged,
            decoration: InputDecoration(
              prefixText: 'Rp ',
              prefixStyle: GoogleFonts.plusJakartaSans(
                fontWeight: FontWeight.w800,
                fontSize: 17,
                color: AppColors.textSecondary,
              ),
              hintText: '0',
              suffixIcon: controller.text.isNotEmpty
                  ? IconButton(
                      tooltip: 'Hapus nominal',
                      icon: const Icon(Icons.close, size: 20),
                      color: AppColors.textMuted,
                      onPressed: onClear,
                    )
                  : null,
            ),
          ),
          const SizedBox(height: 12),

          // Quick Nominals (Dinamis sesuai total tagihan)
          Text(
            'Pilihan Cepat Nominal:',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _quickChip(
                label: 'Uang Pas',
                selected: (amountPaid - totalBill).abs() < 1,
                onTap: () => onSelectQuickNominal(totalBill),
              ),
              ...quickAmounts.map(
                (amt) => _quickChip(
                  label: CurrencyFormatter.format(amt),
                  selected: (amountPaid - amt).abs() < 1,
                  onTap: () => onSelectQuickNominal(amt),
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),
          const Divider(height: 1),
          const SizedBox(height: 10),

          // Kembalian
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Uang Kembalian:',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                CurrencyFormatter.format(changeAmount),
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: isEnough ? AppColors.matchaGreen : AppColors.berryRed,
                ),
              ),
            ],
          ),
          if (!isEnough) ...[
            const SizedBox(height: 4),
            Text(
              'Uang tunai kurang sebesar ${CurrencyFormatter.format(roundedBill - roundedPaid)}',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: AppColors.berryRed,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _quickChip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return ActionChip(
      label: Text(
        label,
        style: GoogleFonts.plusJakartaSans(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: selected ? Colors.white : AppColors.espressoDark,
        ),
      ),
      backgroundColor: selected
          ? AppColors.roastedCoffee
          : const Color(0xFFF6EFE8),
      side: BorderSide(
        color: selected ? AppColors.roastedCoffee : AppColors.borderSubtle,
      ),
      onPressed: onTap,
    );
  }
}

class _QrisPaymentSection extends StatelessWidget {
  final double totalBill;

  const _QrisPaymentSection({required this.totalBill});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Column(
        children: [
          Text(
            'SCAN QRIS DINAMIS COFFI',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: AppColors.espressoDark,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Nominal tagihan otomatis tertera: ${CurrencyFormatter.format(totalBill)}',
            textAlign: TextAlign.center,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.borderSubtle, width: 2),
            ),
            child: QrImageView(
              data:
                  'COFFI-POS|${StoreSettingsService.instance.outletName.toUpperCase()}|AMT:${totalBill.round()}',
              version: QrVersions.auto,
              size: 152,
              backgroundColor: Colors.white,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.matchaGreen,
                ),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  'Mendukung BCA, GoPay, OVO, Dana, ShopeePay',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TransferPaymentSection extends StatelessWidget {
  final TextEditingController refController;

  const _TransferPaymentSection({required this.refController});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Rekening Cafe Tujuan:',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.creamLatte.withOpacity(0.4),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'BCA: 8720-9988-1234',
                  style: GoogleFonts.plusJakartaSans(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  'A/N: PT COFFI Digital Kuliner',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Nomor Referensi Transaksi (Opsional):',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          TextField(
            controller: refController,
            decoration: const InputDecoration(
              hintText: 'e.g. TRF-98234812 atau 4 digit terakhir',
            ),
          ),
        ],
      ),
    );
  }
}

class _OrderSummarySheet extends StatelessWidget {
  final CartProvider cart;

  const _OrderSummarySheet({required this.cart});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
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
                'Ringkasan Pesanan (${cart.totalItemsCount} Item)',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: AppColors.espressoDark,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Atas Nama: ${cart.customerName.isNotEmpty ? cart.customerName : "Pelanggan"}',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12,
                  color: AppColors.textSecondary,
                ),
              ),
              const Divider(height: 20),
              if (cart.items.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Center(
                    child: Text(
                      'Belum ada item di keranjang.',
                      style: GoogleFonts.plusJakartaSans(
                        color: AppColors.textMuted,
                      ),
                    ),
                  ),
                )
              else
                ...cart.items.map(
                  (item) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${item.quantity}x',
                          style: GoogleFonts.plusJakartaSans(
                            fontWeight: FontWeight.w800,
                            color: AppColors.roastedCoffee,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.productName,
                                style: GoogleFonts.plusJakartaSans(
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.espressoDark,
                                ),
                              ),
                              if (item.notes != null &&
                                  item.notes!.trim().isNotEmpty)
                                Text(
                                  item.notes!,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 11,
                                    color: AppColors.textMuted,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          CurrencyFormatter.format(item.subtotal),
                          style: GoogleFonts.plusJakartaSans(
                            fontWeight: FontWeight.w700,
                            color: AppColors.espressoDark,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              const Divider(height: 20),
              _summaryRow(
                'Subtotal',
                CurrencyFormatter.format(cart.subtotalAmount),
              ),
              if (cart.isTaxEnabled) ...[
                const SizedBox(height: 4),
                _summaryRow(
                  cart.taxLabel,
                  CurrencyFormatter.format(cart.taxAmount),
                ),
              ],
              const SizedBox(height: 8),
              _summaryRow(
                'Total Tagihan',
                CurrencyFormatter.format(cart.totalAmount),
                isBold: true,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _summaryRow(String label, String value, {bool isBold = false}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.plusJakartaSans(
              fontSize: isBold ? 14 : 12.5,
              fontWeight: isBold ? FontWeight.w800 : FontWeight.w600,
              color: isBold ? AppColors.espressoDark : AppColors.textSecondary,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          value,
          style: GoogleFonts.plusJakartaSans(
            fontSize: isBold ? 15 : 13,
            fontWeight: isBold ? FontWeight.w900 : FontWeight.w700,
            color: AppColors.espressoDark,
          ),
        ),
      ],
    );
  }
}
