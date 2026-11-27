import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../models/order_item_model.dart';
import '../../../providers/cart_provider.dart';
import '../../../providers/menu_provider.dart';
import '../widgets/customer_payment_sheet.dart';

class CustomerCartTab extends StatelessWidget {
  final VoidCallback onGoToMenu;
  final VoidCallback onOrderPlaced;

  const CustomerCartTab({
    super.key,
    required this.onGoToMenu,
    required this.onOrderPlaced,
  });

  Future<void> _showItemNoteDialog(
    BuildContext context,
    CartProvider cart,
    OrderItemModel item,
  ) async {
    final result = await showDialog<String>(
      context: context,
      builder: (_) => _ItemNoteDialog(
        productName: item.productName,
        initialNote: item.notes ?? '',
      ),
    );

    if (result != null) {
      cart.updateItemNotes(item.id, result);
    }
  }

  String _resolveItemSubtitle(OrderItemModel item, MenuProvider menu) {
    final matchedProducts = menu.products.where((p) => p.id == item.productId);
    if (matchedProducts.isNotEmpty) {
      final product = matchedProducts.first;
      final matchedCategories = menu.categories.where(
        (c) => c.id == product.categoryId,
      );
      if (matchedCategories.isNotEmpty) {
        return matchedCategories.first.name;
      }
    }
    return 'Menu Kafe';
  }

  @override
  Widget build(BuildContext context) {
    final cart = context.watch<CartProvider>();
    final menu = context.watch<MenuProvider>();
    final bottomSafeInset = MediaQuery.of(context).padding.bottom;
    final stickyBottomClearance = 100.0 + bottomSafeInset + 16.0;

    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              20,
              14,
              20,
              cart.items.isEmpty ? stickyBottomClearance : 24,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Keranjang Saya',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 25,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.4,
                          color: AppColors.figmaCoffee,
                        ),
                      ),
                    ),
                    if (cart.items.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF3ECE5),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          '${cart.totalItemsCount} item',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppColors.figmaCoffee,
                          ),
                        ),
                      ),
                  ],
                ),

                const SizedBox(height: 16),

                // Direct 2-Card Order Type Selection (Dine In vs Take Away)
                _DirectOrderTypeSelector(
                  isDineIn: cart.isDineIn,
                  onSelectDineIn: () => cart.setOrderType('dine_in'),
                  onSelectTakeAway: () => cart.setOrderType('takeaway'),
                ),

                const SizedBox(height: 16),

                if (cart.items.isEmpty)
                  _EmptyCartCard(onGoToMenu: onGoToMenu)
                else ...[
                  ...cart.items.map(
                    (item) => _CartItemCard(
                      item: item,
                      categoryLabel: _resolveItemSubtitle(item, menu),
                      imageWidget: _buildItemImage(
                        item.imageUrl ??
                            menu.products
                                .where((p) => p.id == item.productId)
                                .firstOrNull
                                ?.imageUrl,
                        item.productName,
                      ),
                      onDelete: () => cart.removeItem(item.id),
                      onIncrement: () => cart.incrementItem(item.id),
                      onDecrement: () => cart.decrementItem(item.id),
                      onTapNote: () => _showItemNoteDialog(context, cart, item),
                    ),
                  ),

                  const SizedBox(height: 8),

                  // Modern Receipt Style Cost Breakdown Card
                  _PaymentBreakdownCard(
                    subtotal: cart.subtotalAmount,
                    isTaxEnabled: cart.isTaxEnabled,
                    taxLabel: cart.taxLabel,
                    taxAmount: cart.taxAmount,
                    totalAmount: cart.totalAmount,
                  ),
                ],
              ],
            ),
          ),
        ),

        // Sticky Checkout Card above Floating Bottom Navigation Bar
        if (cart.items.isNotEmpty)
          Container(
            padding: EdgeInsets.fromLTRB(16, 12, 16, stickyBottomClearance),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(24),
              ),
              boxShadow: [
                BoxShadow(
                  color: AppColors.figmaCoffee.withOpacity(0.08),
                  blurRadius: 16,
                  offset: const Offset(0, -4),
                ),
              ],
            ),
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
                onPressed: () {
                  CustomerPaymentSheet.show(
                    context,
                    onOrderSuccess: onOrderPlaced,
                  );
                },
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    'Pilih Pembayaran • ${formatRupiah(cart.totalAmount)}',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.2,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildItemImage(String? url, String productName) {
    if (url != null && url.isNotEmpty) {
      if (url.startsWith('assets/')) {
        return Image.asset(
          url,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => _fallbackImage(productName),
        );
      }
      return Image.network(
        url,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => _fallbackImage(productName),
      );
    }
    return _fallbackImage(productName);
  }

  Widget _fallbackImage(String productName) {
    final lower = productName.toLowerCase();
    if (lower.contains('croissant') || lower.contains('pastry')) {
      return Image.asset(
        'assets/images/products/butter_croissant.png',
        fit: BoxFit.cover,
      );
    }
    return Image.asset(
      'assets/images/products/coffi_aren.png',
      fit: BoxFit.cover,
    );
  }
}

class _DirectOrderTypeSelector extends StatelessWidget {
  final bool isDineIn;
  final VoidCallback onSelectDineIn;
  final VoidCallback onSelectTakeAway;

  const _DirectOrderTypeSelector({
    required this.isDineIn,
    required this.onSelectDineIn,
    required this.onSelectTakeAway,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _OrderTypeChoiceCard(
            icon: Icons.restaurant,
            title: 'Dine In',
            subtitle: 'Makan di tempat',
            isSelected: isDineIn,
            onTap: onSelectDineIn,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _OrderTypeChoiceCard(
            icon: Icons.takeout_dining,
            title: 'Take Away',
            subtitle: 'Bawa pulang',
            isSelected: !isDineIn,
            onTap: onSelectTakeAway,
          ),
        ),
      ],
    );
  }
}

class _OrderTypeChoiceCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool isSelected;
  final VoidCallback onTap;

  const _OrderTypeChoiceCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    const activeBg = Color(0xFFF5EBE0);
    const activeColor = AppColors.figmaCoffee;
    const inactiveBorder = Color(0xFFD1D5DB);
    const inactiveColor = Color(0xFF4B5563);

    return Material(
      color: isSelected ? activeBg : Colors.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Stack(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: isSelected ? activeColor : inactiveBorder,
                  width: isSelected ? 1.8 : 1.0,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    icon,
                    size: 22,
                    color: isSelected ? activeColor : inactiveColor,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 14,
                      fontWeight: isSelected
                          ? FontWeight.w800
                          : FontWeight.w700,
                      color: isSelected ? activeColor : inactiveColor,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: isSelected
                          ? activeColor.withOpacity(0.82)
                          : const Color(0xFF6B7280),
                    ),
                  ),
                ],
              ),
            ),
            if (isSelected)
              const Positioned(
                top: 10,
                right: 10,
                child: Icon(Icons.check_circle, size: 18, color: activeColor),
              ),
          ],
        ),
      ),
    );
  }
}

class _CartItemCard extends StatelessWidget {
  final OrderItemModel item;
  final String categoryLabel;
  final Widget imageWidget;
  final VoidCallback onDelete;
  final VoidCallback onIncrement;
  final VoidCallback onDecrement;
  final VoidCallback onTapNote;

  const _CartItemCard({
    required this.item,
    required this.categoryLabel,
    required this.imageWidget,
    required this.onDelete,
    required this.onIncrement,
    required this.onDecrement,
    required this.onTapNote,
  });

  @override
  Widget build(BuildContext context) {
    final hasNote = item.notes != null && item.notes!.trim().isNotEmpty;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFEFE8DE), width: 1.2),
        boxShadow: [
          BoxShadow(
            color: AppColors.figmaCoffee.withOpacity(0.04),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(width: 72, height: 72, child: imageWidget),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Title & Delete Icon
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        item.productName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.2,
                          color: AppColors.figmaCoffee,
                        ),
                      ),
                    ),
                    GestureDetector(
                      onTap: onDelete,
                      behavior: HitTestBehavior.opaque,
                      child: const Padding(
                        padding: EdgeInsets.only(left: 8, bottom: 4),
                        child: Icon(
                          Icons.delete_outline_rounded,
                          color: Color(0xFFD67D72),
                          size: 20,
                        ),
                      ),
                    ),
                  ],
                ),

                Text(
                  categoryLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFF9E8E82),
                  ),
                ),

                const SizedBox(height: 8),

                // Price + Quantity Stepper
                Row(
                  children: [
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          formatRupiah(item.subtotal),
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                            color: AppColors.figmaCoffee,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFFF3ECE5),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 3,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          InkWell(
                            onTap: onDecrement,
                            borderRadius: BorderRadius.circular(12),
                            child: const Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 3,
                              ),
                              child: Icon(
                                Icons.remove_rounded,
                                size: 15,
                                color: AppColors.figmaCoffee,
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            child: Text(
                              '${item.quantity}',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: AppColors.figmaCoffee,
                              ),
                            ),
                          ),
                          InkWell(
                            onTap: onIncrement,
                            borderRadius: BorderRadius.circular(12),
                            child: const Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 3,
                              ),
                              child: Icon(
                                Icons.add_rounded,
                                size: 15,
                                color: AppColors.figmaCoffee,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 6),

                // Optional per-item note trigger
                InkWell(
                  onTap: onTapNote,
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          hasNote
                              ? Icons.edit_note_rounded
                              : Icons.add_comment_outlined,
                          size: 14,
                          color: hasNote
                              ? AppColors.figmaCoffee
                              : const Color(0xFFA18A7B),
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            hasNote ? item.notes! : '+ Tambah catatan',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 11.5,
                              fontWeight: hasNote
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              color: hasNote
                                  ? AppColors.figmaCoffee
                                  : const Color(0xFF9E8E82),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PaymentBreakdownCard extends StatelessWidget {
  final double subtotal;
  final bool isTaxEnabled;
  final String taxLabel;
  final double taxAmount;
  final double totalAmount;

  const _PaymentBreakdownCard({
    required this.subtotal,
    required this.isTaxEnabled,
    required this.taxLabel,
    required this.taxAmount,
    required this.totalAmount,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFEADBCE), width: 1.2),
        boxShadow: [
          BoxShadow(
            color: AppColors.figmaCoffee.withOpacity(0.03),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Rincian Pembayaran',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: AppColors.figmaCoffee,
            ),
          ),
          const SizedBox(height: 12),
          _BreakdownRow(label: 'Subtotal', value: formatRupiah(subtotal)),
          if (isTaxEnabled) ...[
            const SizedBox(height: 6),
            _BreakdownRow(label: taxLabel, value: formatRupiah(taxAmount)),
          ],
          const SizedBox(height: 12),
          CustomPaint(
            size: const Size(double.infinity, 1),
            painter: _DashedLinePainter(color: const Color(0xFFEADBCE)),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Total Bayar',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: AppColors.figmaCoffee,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                formatRupiah(totalAmount),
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
    );
  }
}

class _BreakdownRow extends StatelessWidget {
  final String label;
  final String value;

  const _BreakdownRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: const Color(0xFF9E8E82),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          value,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            color: AppColors.figmaCoffee,
          ),
        ),
      ],
    );
  }
}

class _EmptyCartCard extends StatelessWidget {
  final VoidCallback onGoToMenu;

  const _EmptyCartCard({required this.onGoToMenu});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFEADBCE)),
      ),
      child: Column(
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: const BoxDecoration(
              color: Color(0xFFF7EFE9),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.remove_shopping_cart_outlined,
              size: 32,
              color: AppColors.figmaHazelnut,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'Keranjang masih kosong',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: AppColors.figmaCoffee,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Pilih menu favorit Anda sekarang.',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 13,
              color: const Color(0xFF9E8E82),
            ),
          ),
          const SizedBox(height: 18),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.figmaCoffee,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
            ),
            onPressed: onGoToMenu,
            child: Text(
              'Eksplor Menu Sekarang',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Custom painter for dotted / dashed divider line
class _DashedLinePainter extends CustomPainter {
  final Color color;

  _DashedLinePainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;

    const dashWidth = 6.0;
    const dashSpace = 4.0;
    double startX = 0;

    while (startX < size.width) {
      canvas.drawLine(Offset(startX, 0), Offset(startX + dashWidth, 0), paint);
      startX += dashWidth + dashSpace;
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _ItemNoteDialog extends StatefulWidget {
  final String productName;
  final String initialNote;

  const _ItemNoteDialog({required this.productName, required this.initialNote});

  @override
  State<_ItemNoteDialog> createState() => _ItemNoteDialogState();
}

class _ItemNoteDialogState extends State<_ItemNoteDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialNote);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text(
        'Catatan untuk ${widget.productName}',
        style: GoogleFonts.plusJakartaSans(
          fontSize: 16,
          fontWeight: FontWeight.w800,
          color: AppColors.figmaCoffee,
        ),
      ),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLines: 2,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(
          hintText: 'Contoh: Less ice, tidak pedas, extra es...',
          hintStyle: GoogleFonts.plusJakartaSans(
            fontSize: 12.5,
            color: const Color(0xFFB19A8A),
          ),
          filled: true,
          fillColor: AppColors.figmaCreamBg,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Color(0xFFEADBCE)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Color(0xFFEADBCE)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(
              color: AppColors.figmaCoffee,
              width: 1.5,
            ),
          ),
        ),
      ),
      actions: [
        if (widget.initialNote.isNotEmpty)
          TextButton(
            onPressed: () => Navigator.pop(context, ''),
            child: Text(
              'Hapus',
              style: GoogleFonts.plusJakartaSans(
                color: AppColors.berryRed,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(
            'Batal',
            style: GoogleFonts.plusJakartaSans(
              color: const Color(0xFF8C7769),
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.figmaCoffee,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          onPressed: () => Navigator.pop(context, _controller.text.trim()),
          child: const Text('Simpan'),
        ),
      ],
    );
  }
}
