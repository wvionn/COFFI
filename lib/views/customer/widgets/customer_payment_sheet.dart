import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/order_status.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/cart_provider.dart';
import '../../../providers/order_provider.dart';
import '../../../services/supabase_service.dart';

class CustomerPaymentSheet extends StatefulWidget {
  final VoidCallback onOrderSuccess;

  const CustomerPaymentSheet({
    super.key,
    required this.onOrderSuccess,
  });

  static Future<void> show(BuildContext context, {required VoidCallback onOrderSuccess}) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => CustomerPaymentSheet(onOrderSuccess: onOrderSuccess),
    );
  }

  @override
  State<CustomerPaymentSheet> createState() => _CustomerPaymentSheetState();
}

class _CustomerPaymentSheetState extends State<CustomerPaymentSheet> {
  String _selectedMethod = 'qris'; // 'qris', 'cash', 'transfer'
  late TextEditingController _nameController;
  late TextEditingController _notesController;
  bool _isSubmitting = false;

  static String _sanitizeDefaultName(String? raw) {
    if (raw == null || raw.trim().isEmpty) return '';
    return raw
        .replaceAll(RegExp(r'\s*\(Pelanggan\)\s*', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  @override
  void initState() {
    super.initState();
    final auth = context.read<AuthProvider>();
    final cart = context.read<CartProvider>();
    final fallbackName = _sanitizeDefaultName(auth.currentProfile?.fullName);
    _nameController = TextEditingController(
      text: cart.customerName.isNotEmpty
          ? _sanitizeDefaultName(cart.customerName)
          : fallbackName,
    );
    _notesController = TextEditingController(text: cart.generalNotes);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _handleConfirmPayment() async {
    final cart = context.read<CartProvider>();
    final auth = context.read<AuthProvider>();
    final orderProv = context.read<OrderProvider>();

    if (cart.items.isEmpty) return;

    setState(() => _isSubmitting = true);

    final fallbackCustomer = _sanitizeDefaultName(auth.currentProfile?.fullName);
    cart.setCustomerName(_nameController.text.trim());
    cart.setGeneralNotes(_notesController.text.trim());

    final order = await orderProv.checkout(
      orderType: cart.orderType,
      tableId: null,
      tableNumber: null,
      customerId:
          auth.currentProfile?.id ??
          SupabaseService.instance.currentAuthUserId,
      customerName: cart.customerName.isNotEmpty
          ? cart.customerName
          : (fallbackCustomer.isNotEmpty ? fallbackCustomer : 'Pelanggan'),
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
    );

    if (!mounted) return;
    setState(() => _isSubmitting = false);

    if (order != null) {
      cart.clearCart();
      Navigator.pop(context); // Close payment sheet
      widget.onOrderSuccess();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            orderProv.errorMessage ?? 'Gagal membuat pesanan. Silakan coba lagi.',
          ),
          backgroundColor: AppColors.berryRed,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final cart = context.watch<CartProvider>();
    final size = MediaQuery.of(context).size;
    final viewInsets = MediaQuery.of(context).viewInsets;

    return AnimatedPadding(
      duration: const Duration(milliseconds: 150),
      curve: Curves.easeOut,
      padding: EdgeInsets.only(bottom: viewInsets.bottom),
      child: Container(
        constraints: BoxConstraints(maxHeight: size.height * 0.9),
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
                          'Pilih Metode Pembayaran',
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
                          'Total Pembayaran: ${formatRupiah(cart.totalAmount)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF8C7769),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(
                      Icons.close_rounded,
                      color: AppColors.figmaCoffee,
                    ),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),

            const Divider(height: 1, color: Color(0xFFEADBCE)),

            // Body Scrollable
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
                physics: const BouncingScrollPhysics(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 3 Consistent Radio Cards (Tanpa card QRIS Otomatis Terverifikasi)
                    _buildPaymentCard(
                      id: 'qris',
                      title: 'QRIS',
                      subtitle: 'GoPay, OVO, Dana, ShopeePay, BCA, Mandiri',
                      icon: Icons.qr_code_scanner_rounded,
                    ),
                    const SizedBox(height: 10),
                    _buildPaymentCard(
                      id: 'cash',
                      title: 'Bayar Tunai di Kasir',
                      subtitle: 'Lakukan pembayaran langsung di counter kasir',
                      icon: Icons.point_of_sale_rounded,
                    ),
                    const SizedBox(height: 10),
                    _buildPaymentCard(
                      id: 'transfer',
                      title: 'Transfer Bank',
                      subtitle: 'BCA, Mandiri, BNI, BRI Virtual Account',
                      icon: Icons.account_balance_rounded,
                    ),

                    const SizedBox(height: 20),

                    // Customer Name & Notes Inputs
                    Text(
                      'INFORMASI PEMESAN',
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
                      decoration: InputDecoration(
                        labelText: 'Nama Pemesan',
                        hintText: 'Masukkan nama Anda',
                        labelStyle: GoogleFonts.plusJakartaSans(
                          fontSize: 13,
                          color: const Color(0xFF8C7769),
                        ),
                        filled: true,
                        fillColor: const Color(0xFFFAF6F2),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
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
                          borderSide: const BorderSide(
                            color: AppColors.figmaCoffee,
                            width: 1.5,
                          ),
                        ),
                      ),
                    ),

                    const SizedBox(height: 12),

                    TextField(
                      controller: _notesController,
                      maxLines: 2,
                      minLines: 1,
                      decoration: InputDecoration(
                        labelText: 'Catatan Pesanan (Opsional)',
                        hintText: 'Contoh: Jangan terlalu manis, meja pojok...',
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
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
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
                          borderSide: const BorderSide(
                            color: AppColors.figmaCoffee,
                            width: 1.5,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Sticky Bottom Button
            Container(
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
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                      ),
                    ),
                    onPressed: _isSubmitting ? null : _handleConfirmPayment,
                    child: _isSubmitting
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              color: Colors.white,
                              strokeWidth: 2,
                            ),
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
            ),
          ],
        ),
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
              color: isSelected ? AppColors.figmaCoffee : const Color(0xFFEADBCE),
              width: isSelected ? 1.8 : 1.2,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: isSelected ? AppColors.figmaCoffee : const Color(0xFFF5ECE4),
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
                        fontWeight: isSelected ? FontWeight.w800 : FontWeight.w700,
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
                    color: isSelected ? AppColors.figmaCoffee : const Color(0xFFBFAF9E),
                    width: 2,
                  ),
                  color: isSelected ? AppColors.figmaCoffee : Colors.transparent,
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

