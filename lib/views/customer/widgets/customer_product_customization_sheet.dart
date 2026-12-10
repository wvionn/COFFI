import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/supabase_config.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../core/widgets/keyboard_inset_padding.dart';
import '../../../models/product_model.dart';
import '../../../providers/cart_provider.dart';
import '../../../providers/menu_provider.dart';
import 'favorite_heart_button.dart';

class CustomerProductCustomizationSheet extends StatefulWidget {
  final ProductModel product;
  final bool showFavoriteButton;

  const CustomerProductCustomizationSheet({
    super.key,
    required this.product,
    this.showFavoriteButton = true,
  });

  static Future<void> show(
    BuildContext context,
    ProductModel product, {
    bool showFavoriteButton = true,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => CustomerProductCustomizationSheet(
        product: product,
        showFavoriteButton: showFavoriteButton,
      ),
    );
  }

  @override
  State<CustomerProductCustomizationSheet> createState() =>
      _CustomerProductCustomizationSheetState();
}

class _CustomerProductCustomizationSheetState
    extends State<CustomerProductCustomizationSheet> {
  // Temperature: 'Ice' or 'Hot'
  String _selectedTemperature = 'Ice';

  // Sugar Level: 'NORMAL', 'LESS', 'NO SUGAR'
  String _selectedSugar = 'NORMAL';

  // Spice Level for spicy food items (e.g. Nasi Goreng, Mie)
  String _selectedSpice = 'Sedang';

  // Add-ons
  bool _extraShot = false;
  bool _oatMilk = false;

  final double _extraShotPrice = 5000.0;
  final double _oatMilkPrice = 10000.0;
  final TextEditingController _foodNoteController = TextEditingController();
  int _quantity = 1;

  bool get _isOutOfStock => !widget.product.isActive || widget.product.isOutOfStock;

  @override
  void dispose() {
    _foodNoteController.dispose();
    super.dispose();
  }

  bool _isBeverageProduct(BuildContext context) {
    MenuProvider? menu;
    try {
      menu = context.read<MenuProvider>();
    } catch (_) {
      menu = null;
    }
    final catName = menu?.categories
        .where((c) => c.id == widget.product.categoryId)
        .map((c) => c.name.toLowerCase())
        .firstOrNull;
    final prodName = widget.product.name.toLowerCase();
    const foodKeywords = [
      'food',
      'meal',
      'makanan',
      'pastry',
      'snack',
      'dessert',
      'croissant',
      'fries',
      'kentang',
      'nasi',
      'mie',
      'bakmi',
      'kwetiau',
      'bihun',
      'ayam',
      'sambal',
      'geprek',
      'rice',
      'pasta',
      'spaghetti',
      'roti',
      'cake',
      'toast',
      'waffle',
      'donut',
      'sandwich',
      'burger',
      'beans',
      'biji',
    ];
    if (catName != null && foodKeywords.any((k) => catName.contains(k))) {
      return false;
    }
    if (foodKeywords.any((k) => prodName.contains(k))) {
      return false;
    }
    return true;
  }

  bool _isSpicyFoodProduct() {
    final prodName = widget.product.name.toLowerCase();
    const spicyKeywords = [
      'nasi goreng',
      'nasi',
      'mie',
      'bakmi',
      'kwetiau',
      'bihun',
      'ayam',
      'sambal',
      'geprek',
      'rice',
      'pasta',
      'spaghetti',
    ];
    return spicyKeywords.any((k) => prodName.contains(k));
  }

  double _unitPriceFor({required bool isBeverage}) {
    if (!isBeverage) return widget.product.price;
    double total = widget.product.price;
    if (_extraShot) total += _extraShotPrice;
    if (_oatMilk) total += _oatMilkPrice;
    return total;
  }

  String _buildFormattedNotes({required bool isBeverage}) {
    if (!isBeverage) {
      final List<String> foodParts = [];
      if (_isSpicyFoodProduct()) {
        foodParts.add(_selectedSpice);
      }
      final customNote = _foodNoteController.text.trim();
      if (customNote.isNotEmpty) {
        foodParts.add(customNote);
      }
      return foodParts.join(', ');
    }
    final List<String> notes = [];
    notes.add(_selectedTemperature);

    if (_selectedSugar == 'NORMAL') {
      notes.add('Normal Sugar');
    } else if (_selectedSugar == 'LESS') {
      notes.add('Less Sugar');
    } else {
      notes.add('No Sugar');
    }

    if (_extraShot) notes.add('Extra Shot (+Rp 5.000)');
    if (_oatMilk) notes.add('Oat Milk (+Rp 10.000)');

    return notes.join(', ');
  }

  void _handleAddToCart() {
    if (_isOutOfStock) return;
    final isBeverage = _isBeverageProduct(context);
    final unitPrice = _unitPriceFor(isBeverage: isBeverage);
    final notes = _buildFormattedNotes(isBeverage: isBeverage);
    final cart = context.read<CartProvider>();
    cart.addItem(
      product: widget.product,
      quantity: _quantity,
      notes: notes.isNotEmpty ? notes : null,
      customUnitPrice: unitPrice,
    );

    Navigator.pop(context);

    final qtyPrefix = _quantity > 1 ? '$_quantity x ' : '';
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$qtyPrefix${widget.product.name} ditambahkan ke keranjang.'),
        duration: const Duration(seconds: 2),
        backgroundColor: AppColors.figmaCoffee,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final isLargeText = MediaQuery.textScalerOf(context).scale(1.0) > 1.35;
    final headerImageHeight = size.height < 700
        ? 170.0
        : (size.height < 820 ? 190.0 : 215.0);
    final isBeverage = _isBeverageProduct(context);
    final unitPrice = _unitPriceFor(isBeverage: isBeverage);
    final totalPrice = unitPrice * _quantity;
    final canDecrement = !_isOutOfStock && _quantity > 1;
    final canIncrement =
        !_isOutOfStock &&
        (!widget.product.trackStock || _quantity < widget.product.stock);

    return KeyboardInsetPadding(
      child: Container(
        constraints: BoxConstraints(maxHeight: size.height * 0.92),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Scrollable Body
            Flexible(
              child: SingleChildScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                physics: const BouncingScrollPhysics(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Top Hero Image with Close Button
                    Stack(
                      children: [
                        ClipRRect(
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(28),
                          ),
                          child: SizedBox(
                            width: double.infinity,
                            height: headerImageHeight,
                            child: _buildHeaderImage(widget.product.imageUrl),
                          ),
                        ),

                        // Circular Close 'X' Button on top left (44x44 tap target)
                        Positioned(
                          top: 10,
                          left: 10,
                          child: Semantics(
                            button: true,
                            label: 'Tutup detail produk',
                            child: Material(
                              color: Colors.transparent,
                              child: InkWell(
                                customBorder: const CircleBorder(),
                                onTap: () => Navigator.pop(context),
                                child: SizedBox(
                                  width: 44,
                                  height: 44,
                                  child: Center(
                                    child: Container(
                                      width: 36,
                                      height: 36,
                                      decoration: BoxDecoration(
                                        color: Colors.black.withOpacity(0.55),
                                        shape: BoxShape.circle,
                                      ),
                                      child: const Icon(
                                        Icons.close_rounded,
                                        color: Colors.white,
                                        size: 20,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),

                        // Love Favorite Button on top right
                        if (widget.showFavoriteButton)
                          Positioned(
                            top: 10,
                            right: 10,
                            child: FavoriteHeartButton(
                              productId: widget.product.id,
                              productName: widget.product.name,
                              size: 44,
                              iconSize: 21,
                            ),
                          ),
                      ],
                    ),

                    // Product Info Section
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Title & Price Row (stacks cleanly at large text scales)
                          if (isLargeText)
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  widget.product.name,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 22,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.3,
                                    color: AppColors.figmaCoffee,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  formatRupiah(widget.product.price),
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.3,
                                    color: AppColors.figmaCoffee,
                                  ),
                                ),
                              ],
                            )
                          else
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Text(
                                    widget.product.name,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 22,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.3,
                                      color: AppColors.figmaCoffee,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Flexible(
                                  flex: 0,
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      formatRupiah(widget.product.price),
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: -0.3,
                                        color: AppColors.figmaCoffee,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),

                          if ((widget.product.description ?? '')
                              .trim()
                              .isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(
                              widget.product.description!.trim(),
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 13,
                                height: 1.4,
                                fontWeight: FontWeight.w400,
                                color: AppColors.textMuted,
                              ),
                            ),
                          ],

                          const SizedBox(height: 20),

                          if (isBeverage) ...[
                            // 1. TEMPERATURE SECTION
                            _buildSectionHeader('TEMPERATURE'),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: _buildPillOption(
                                    label: 'Ice',
                                    icon: Icons.ac_unit_rounded,
                                    isSelected: _selectedTemperature == 'Ice',
                                    onTap: () => setState(
                                      () => _selectedTemperature = 'Ice',
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: _buildPillOption(
                                    label: 'Hot',
                                    icon: Icons.local_fire_department_rounded,
                                    isSelected: _selectedTemperature == 'Hot',
                                    onTap: () => setState(
                                      () => _selectedTemperature = 'Hot',
                                    ),
                                  ),
                                ),
                              ],
                            ),

                            const SizedBox(height: 20),

                            // 2. SUGAR LEVEL SECTION
                            _buildSectionHeader('SUGAR LEVEL'),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: _buildTextPill(
                                    label: 'NORMAL',
                                    isSelected: _selectedSugar == 'NORMAL',
                                    onTap: () => setState(
                                      () => _selectedSugar = 'NORMAL',
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: _buildTextPill(
                                    label: 'LESS',
                                    isSelected: _selectedSugar == 'LESS',
                                    onTap: () =>
                                        setState(() => _selectedSugar = 'LESS'),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: _buildTextPill(
                                    label: 'NO SUGAR',
                                    isSelected: _selectedSugar == 'NO SUGAR',
                                    onTap: () => setState(
                                      () => _selectedSugar = 'NO SUGAR',
                                    ),
                                  ),
                                ),
                              ],
                            ),

                            const SizedBox(height: 20),

                            // 3. ADD-ONS SECTION
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                _buildSectionHeader('ADD-ONS'),
                                Text(
                                  'Opsional',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.textMuted,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),

                            // Add-on 1: Extra Shot
                            _buildAddOnCard(
                              title: 'Extra Shot',
                              price: '+${formatRupiah(_extraShotPrice)}',
                              isChecked: _extraShot,
                              onToggle: () =>
                                  setState(() => _extraShot = !_extraShot),
                            ),

                            const SizedBox(height: 10),

                            // Add-on 2: Oat Milk
                            _buildAddOnCard(
                              title: 'Oat Milk',
                              price: '+${formatRupiah(_oatMilkPrice)}',
                              isChecked: _oatMilk,
                              onToggle: () =>
                                  setState(() => _oatMilk = !_oatMilk),
                            ),
                          ] else ...[
                            if (_isSpicyFoodProduct()) ...[
                              _buildSectionHeader('TINGKAT KEPEDASAN'),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Expanded(
                                    child: _buildTextPill(
                                      label: 'TIDAK PEDAS',
                                      isSelected:
                                          _selectedSpice == 'Tidak Pedas',
                                      onTap: () => setState(
                                        () => _selectedSpice = 'Tidak Pedas',
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: _buildTextPill(
                                      label: 'SEDANG',
                                      isSelected: _selectedSpice == 'Sedang',
                                      onTap: () => setState(
                                        () => _selectedSpice = 'Sedang',
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: _buildTextPill(
                                      label: 'PEDAS',
                                      isSelected: _selectedSpice == 'Pedas',
                                      onTap: () => setState(
                                        () => _selectedSpice = 'Pedas',
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 20),
                            ],
                            _buildSectionHeader('CATATAN PENYAJIAN (OPSIONAL)'),
                            const SizedBox(height: 10),
                            TextField(
                              controller: _foodNoteController,
                              maxLines: 2,
                              decoration: InputDecoration(
                                hintText:
                                    'Contoh: Hangatkan, saus terpisah, tanpa pedas...',
                                hintStyle: GoogleFonts.plusJakartaSans(
                                  fontSize: 12.5,
                                  color: AppColors.textMuted,
                                ),
                                filled: true,
                                fillColor: const Color(0xFFFAF6F2),
                                contentPadding: const EdgeInsets.all(14),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  borderSide: const BorderSide(
                                    color: Color(0xFF98877A),
                                  ),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  borderSide: const BorderSide(
                                    color: Color(0xFF98877A),
                                  ),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  borderSide: const BorderSide(
                                    color: AppColors.figmaCoffee,
                                    width: 1.8,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Sticky Bottom Bar with Quantity Stepper + Total CTA
            Container(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border(
                  top: BorderSide(
                    color: const Color(0xFFEADBCE).withOpacity(0.85),
                    width: 1,
                  ),
                ),
              ),
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Jumlah Pesanan',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.figmaCoffee,
                                ),
                              ),
                              if (widget.product.trackStock)
                                Text(
                                  _isOutOfStock
                                      ? 'Stok sedang habis'
                                      : 'Stok tersedia: ${widget.product.stock}',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: _isOutOfStock
                                        ? const Color(0xFF991B1B)
                                        : AppColors.textMuted,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Container(
                          decoration: BoxDecoration(
                            color: const Color(0xFFFAF6F2),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: const Color(0xFF98877A),
                              width: 1.1,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Semantics(
                                button: true,
                                enabled: canDecrement,
                                label: 'Kurangi jumlah',
                                child: InkWell(
                                  onTap: canDecrement
                                      ? () => setState(() => _quantity--)
                                      : null,
                                  borderRadius: const BorderRadius.horizontal(
                                    left: Radius.circular(15),
                                  ),
                                  child: SizedBox(
                                    width: 44,
                                    height: 44,
                                    child: Center(
                                      child: Icon(
                                        Icons.remove_rounded,
                                        size: 20,
                                        color: canDecrement
                                            ? AppColors.figmaCoffee
                                            : const Color(0xFFA8998E),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              ConstrainedBox(
                                constraints: const BoxConstraints(minWidth: 32),
                                child: Semantics(
                                  label: 'Jumlah $_quantity',
                                  child: Center(
                                    child: Text(
                                      '$_quantity',
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w800,
                                        color: _isOutOfStock
                                            ? AppColors.textMuted
                                            : AppColors.figmaCoffee,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              Semantics(
                                button: true,
                                enabled: canIncrement,
                                label: 'Tambah jumlah',
                                child: InkWell(
                                  onTap: canIncrement
                                      ? () => setState(() => _quantity++)
                                      : null,
                                  borderRadius: const BorderRadius.horizontal(
                                    right: Radius.circular(15),
                                  ),
                                  child: SizedBox(
                                    width: 44,
                                    height: 44,
                                    child: Center(
                                      child: Icon(
                                        Icons.add_rounded,
                                        size: 20,
                                        color: canIncrement
                                            ? AppColors.figmaCoffee
                                            : const Color(0xFFA8998E),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 52),
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.figmaCoffee,
                            disabledBackgroundColor: const Color(0xFFE5E7EB),
                            foregroundColor: Colors.white,
                            disabledForegroundColor: const Color(0xFF4B5563),
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(18),
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 12,
                            ),
                          ),
                          onPressed: _isOutOfStock ? null : _handleAddToCart,
                          child: _isOutOfStock
                              ? Text(
                                  'STOK HABIS',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.6,
                                  ),
                                )
                              : isLargeText
                              ? Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        'TAMBAH KE KERANJANG',
                                        maxLines: 1,
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: 0.6,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        formatRupiah(totalPrice),
                                        maxLines: 1,
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 17,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: -0.2,
                                        ),
                                      ),
                                    ),
                                  ],
                                )
                              : Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Expanded(
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        alignment: Alignment.centerLeft,
                                        child: Text(
                                          'TAMBAH KE KERANJANG',
                                          maxLines: 1,
                                          style: GoogleFonts.plusJakartaSans(
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: 0.6,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Flexible(
                                      flex: 0,
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        alignment: Alignment.centerRight,
                                        child: Text(
                                          formatRupiah(totalPrice),
                                          maxLines: 1,
                                          style: GoogleFonts.plusJakartaSans(
                                            fontSize: 17,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: -0.2,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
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
    );
  }

  Widget _buildSectionHeader(String title) {
    return Text(
      title,
      style: GoogleFonts.plusJakartaSans(
        fontSize: 11.5,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.8,
        color: AppColors.figmaCoffee,
      ),
    );
  }

  Widget _buildPillOption({
    required String label,
    required IconData icon,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return Semantics(
      button: true,
      selected: isSelected,
      label: label,
      child: Material(
        color: isSelected ? const Color(0xFFF7EFE9) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            constraints: const BoxConstraints(minHeight: 46),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isSelected
                    ? AppColors.figmaCoffee
                    : const Color(0xFF98877A),
                width: isSelected ? 1.6 : 1.0,
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  size: 16,
                  color: isSelected
                      ? AppColors.figmaCoffee
                      : AppColors.textSecondary,
                ),
                const SizedBox(width: 8),
                Text(
                  label,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13,
                    fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                    color: isSelected
                        ? AppColors.figmaCoffee
                        : AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTextPill({
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return Semantics(
      button: true,
      selected: isSelected,
      label: label,
      child: Material(
        color: isSelected ? const Color(0xFFF7EFE9) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isSelected
                    ? AppColors.figmaCoffee
                    : const Color(0xFF98877A),
                width: isSelected ? 1.6 : 1.0,
              ),
            ),
            child: Text(
              label,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 11.5,
                fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                letterSpacing: 0.4,
                color: isSelected
                    ? AppColors.figmaCoffee
                    : AppColors.textSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAddOnCard({
    required String title,
    required String price,
    required bool isChecked,
    required VoidCallback onToggle,
  }) {
    return Semantics(
      checked: isChecked,
      label: '$title $price',
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onToggle,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isChecked
                    ? AppColors.figmaCoffee
                    : const Color(0xFF98877A),
                width: isChecked ? 1.5 : 1.1,
              ),
            ),
            child: Row(
              children: [
                // Custom Checkbox
                Container(
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(
                      color: isChecked
                          ? AppColors.figmaCoffee
                          : const Color(0xFF98877A),
                      width: 1.5,
                    ),
                    color: isChecked
                        ? AppColors.figmaCoffee
                        : Colors.transparent,
                  ),
                  child: isChecked
                      ? const Icon(
                          Icons.check_rounded,
                          size: 14,
                          color: Colors.white,
                        )
                      : null,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    title,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.figmaCoffee,
                    ),
                  ),
                ),
                Text(
                  price,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textMuted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeaderImage(String? url) {
    final raw = url?.trim();
    if (raw == null || raw.isEmpty) {
      return Image.asset(
        'assets/images/products/coffi_aren.png',
        fit: BoxFit.cover,
      );
    }

    String resolved = raw;
    if (!resolved.startsWith('http://') &&
        !resolved.startsWith('https://') &&
        !resolved.startsWith('assets/')) {
      final base = SupabaseConfig.supabaseUrl.trim().replaceAll(
        RegExp(r'/+$'),
        '',
      );
      if (base.isNotEmpty) {
        final cleanPath = resolved.replaceFirst(RegExp(r'^/+'), '');
        resolved = cleanPath.startsWith('storage/v1/')
            ? '$base/$cleanPath'
            : '$base/storage/v1/object/public/$cleanPath';
      }
    }

    if (resolved.startsWith('assets/')) {
      return Image.asset(
        resolved,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => Image.asset(
          'assets/images/products/coffi_aren.png',
          fit: BoxFit.cover,
        ),
      );
    }
    return Image.network(
      resolved,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => Image.asset(
        'assets/images/products/coffi_aren.png',
        fit: BoxFit.cover,
      ),
    );
  }
}

