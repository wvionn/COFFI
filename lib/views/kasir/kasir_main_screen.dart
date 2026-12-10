import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import '../../core/constants/app_colors.dart';
import '../../core/utils/currency_formatter.dart';
import '../../models/product_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/cart_provider.dart';
import '../../providers/menu_provider.dart';
import '../../providers/order_provider.dart';
import '../../services/kasir_shift_service.dart';
import '../admin/admin_main_screen.dart';
import '../admin/tabs/admin_settings_tab.dart';
import '../admin/widgets/admin_header.dart';
import 'cart_checkout_screen.dart';
import 'kasir_barcode_scanner_screen.dart';
import 'kasir_orders_tracking_screen.dart';
import 'kasir_report_screen.dart';
import 'widgets/item_modifier_sheet.dart';
import 'widgets/kasir_home_view.dart';
import 'widgets/kasir_profile_menu_sheet.dart';

class KasirMainScreen extends StatefulWidget {
  final bool isOpenedFromAdmin;

  const KasirMainScreen({super.key, this.isOpenedFromAdmin = false});

  @override
  State<KasirMainScreen> createState() => _KasirMainScreenState();
}

class _KasirMainScreenState extends State<KasirMainScreen> {
  int _navIndex =
      1; // 0: Beranda Kasir, 1: Kasir POS, 2: Antrean, 3: Laporan, 4: Pengaturan
  String? _selectedCategoryId; // null = Semua
  late TextEditingController _searchController;
  bool _shown24HourPrompt = false;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(
      text: context.read<MenuProvider>().searchQuery,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkShift24Hours();
      if (mounted) {
        context.read<OrderProvider>().refreshOrders();
      }
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _checkShift24Hours() async {
    await KasirShiftService.instance.load();
    if (!mounted) return;
    final shift = KasirShiftService.instance;
    if (shift.isOver24Hours && !_shown24HourPrompt) {
      _shown24HourPrompt = true;
      await _showOver24HoursShiftDialog();
    }
  }

  Future<void> _showOver24HoursShiftDialog() async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Row(
          children: [
            const Icon(
              Icons.schedule_rounded,
              color: Color(0xFFD97706),
              size: 24,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Shift Sudah Lewat 24 Jam',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: AppColors.espressoDark,
                ),
              ),
            ),
          ],
        ),
        content: Text(
          'Shift kasir sebelumnya belum ditutup selama lebih dari 24 jam. Pilih "Lanjut Shift" untuk meneruskan shift ini, atau "Tutup Shift" terlebih dahulu lalu buka shift baru dengan mengisi modal kas.',
          style: GoogleFonts.plusJakartaSans(
            fontSize: 13,
            height: 1.45,
            color: AppColors.textSecondary,
          ),
        ),
        actions: [
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF92400E),
              side: const BorderSide(color: Color(0xFFF59E0B)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: () async {
              Navigator.pop(dialogCtx);
              await KasirShiftService.instance.continueShift();
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Status shift diperbarui: Lanjut Shift.'),
                    backgroundColor: Color(0xFF4A2E21),
                  ),
                );
              }
            },
            child: Text(
              'Lanjut Shift',
              style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w800),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.espressoDark,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: () {
              Navigator.pop(dialogCtx);
              _openKasirReport(
                openCloseShiftOnStart: true,
                reopenAfterClose: true,
              );
            },
            child: Text(
              'Tutup Shift',
              style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }

  void _openBarcodeScanner() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const KasirBarcodeScannerScreen()),
    );
  }

  void _openAntrean() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const KasirOrdersTrackingScreen()),
    );
  }

  void _openKasirReport({
    int initialTabIndex = 0,
    bool openCloseShiftOnStart = false,
    bool reopenAfterClose = false,
  }) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => KasirReportScreen(
          initialTabIndex: initialTabIndex,
          openCloseShiftOnStart: openCloseShiftOnStart,
          reopenAfterClose: reopenAfterClose,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final cart = context.watch<CartProvider>();
    final menu = context.watch<MenuProvider>();
    final orderProvider = context.watch<OrderProvider>();

    final activeOrdersCount = orderProvider.orders
        .where(
          (o) =>
              !o.isCancelled &&
              !o.isCompleted &&
              (!o.isWaitingValidation || o.isCashPayment),
        )
        .length;

    final activeCategories = menu.categories
        .where((c) => c.isActive)
        .toList();
    final effectiveCategoryId = (_selectedCategoryId != null &&
            activeCategories.any((c) => c.id == _selectedCategoryId))
        ? _selectedCategoryId
        : null;

    // Filter products based on exact selected category ID (no broken fuzzy substring matching)
    List<ProductModel> displayedProducts = menu.filteredProducts
        .where((p) => p.isActive)
        .toList();
    if (effectiveCategoryId != null) {
      displayedProducts = displayedProducts
          .where((p) => p.categoryId == effectiveCategoryId)
          .toList();
    }

    return Scaffold(
      backgroundColor:
          AppColors.softSand, // Warm cafe sand/oat cream matching Image 2
      body: SafeArea(
        bottom: false,
        child: Stack(
          children: [
            Column(
              children: [
                // Top Admin Banner (If opened from Admin)
                if (widget.isOpenedFromAdmin ||
                    (auth.currentProfile?.isAdmin == true))
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    color: AppColors.espressoDark,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.admin_panel_settings,
                              color: AppColors.creamLatte,
                              size: 18,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Mode POS (Admin Aktif)',
                              style: GoogleFonts.plusJakartaSans(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                        InkWell(
                          onTap: () {
                            if (Navigator.canPop(context)) {
                              Navigator.pop(context);
                            } else {
                              Navigator.pushReplacement(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => const AdminMainScreen(),
                                ),
                              );
                            }
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.activePillCream,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.arrow_back,
                                  color: AppColors.espressoDark,
                                  size: 14,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  'Kembali ke Admin',
                                  style: GoogleFonts.plusJakartaSans(
                                    color: AppColors.espressoDark,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                // Main Content: Beranda Kasir (tab 0) vs Kasir POS Katalog (tab 1)
                if (_navIndex == 0)
                  Expanded(
                    child: KasirHomeView(
                      onOpenKasirPos: () => setState(() => _navIndex = 1),
                      onOpenBarcodeScanner: _openBarcodeScanner,
                      onOpenAntrean: _openAntrean,
                      onOpenLaporan: () => _openKasirReport(),
                      onContinueShift: () async {
                        await KasirShiftService.instance.continueShift();
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Shift dilanjutkan. Jangan lupa tutup shift setelah selesai.',
                              ),
                              backgroundColor: Color(0xFF4A2E21),
                            ),
                          );
                        }
                      },
                      onCloseShiftThenReopen: () => _openKasirReport(
                        openCloseShiftOnStart: true,
                        reopenAfterClose: true,
                      ),
                    ),
                  )
                else ...[
                  // Top Search Row + Scan Barcode Button
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 14, 18, 12),
                    child: Row(
                      children: [
                        // Search Input Field
                        Expanded(
                          child: Container(
                            height: 48,
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(16),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withOpacity(0.04),
                                  blurRadius: 10,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: TextField(
                              controller: _searchController,
                              onChanged: (val) {
                                menu.setSearchQuery(val);
                                setState(() {});
                              },
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 14,
                                color: AppColors.textPrimary,
                              ),
                              decoration: InputDecoration(
                                hintText: 'Cari produk...',
                                hintStyle: GoogleFonts.plusJakartaSans(
                                  fontSize: 13,
                                  color: AppColors.textMuted,
                                  fontWeight: FontWeight.w500,
                                ),
                                prefixIcon: const Icon(
                                  Icons.search_rounded,
                                  color: AppColors.textMuted,
                                  size: 22,
                                ),
                                suffixIcon: _searchController.text.isNotEmpty
                                    ? IconButton(
                                        tooltip: 'Hapus pencarian',
                                        icon: const Icon(
                                          Icons.close_rounded,
                                          size: 18,
                                          color: AppColors.textMuted,
                                        ),
                                        onPressed: () {
                                          _searchController.clear();
                                          menu.setSearchQuery('');
                                          setState(() {});
                                        },
                                      )
                                    : null,
                                border: InputBorder.none,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 14,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),

                        // Scan Barcode Button
                        Tooltip(
                          message: 'Scan Barcode',
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: _openBarcodeScanner,
                            child: Container(
                              width: 48,
                              height: 48,
                              decoration: BoxDecoration(
                                color: AppColors.darkBarcodeBg, // #1E232A
                                borderRadius: BorderRadius.circular(14),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withOpacity(0.12),
                                    blurRadius: 8,
                                    offset: const Offset(0, 3),
                                  ),
                                ],
                              ),
                              alignment: Alignment.center,
                              child: const Icon(
                                Icons.qr_code_scanner_rounded,
                                color: Colors.white,
                                size: 22,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Horizontal Category Chips (Dynamic from Database)
                  SizedBox(
                    height: 40,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      children: [
                        _buildPillChip(
                          label: 'Semua',
                          categoryId: null,
                          activeCategoryId: effectiveCategoryId,
                        ),
                        ...activeCategories.map(
                          (c) => _buildPillChip(
                            label: c.name,
                            categoryId: c.id,
                            activeCategoryId: effectiveCategoryId,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 12),

                  // 2-Column Product Grid
                  Expanded(
                    child: menu.isLoading
                        ? const Center(
                            child: CircularProgressIndicator(
                              color: AppColors.roastedCoffee,
                            ),
                          )
                        : displayedProducts.isEmpty
                        ? Center(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(
                                  Icons.search_off_rounded,
                                  size: 54,
                                  color: AppColors.textMuted,
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  'Menu tidak ditemukan',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Coba ubah kata kunci atau pilih kategori lain.',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 12,
                                    color: AppColors.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          )
                        : GridView.builder(
                            padding: EdgeInsets.fromLTRB(
                              18,
                              4,
                              18,
                              cart.items.isNotEmpty ? 180 : 120,
                            ), // Bottom space for floating cart + bottom nav
                            gridDelegate:
                                const SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 2,
                                  crossAxisSpacing: 14,
                                  mainAxisSpacing: 16,
                                  childAspectRatio:
                                      0.68, // Fits image, title, variant, price & stock perfectly
                                ),
                            itemCount: displayedProducts.length,
                            itemBuilder: (context, index) {
                              final product = displayedProducts[index];
                              return _buildProductCard(context, product, cart);
                            },
                          ),
                  ),
                ],
              ],
            ),

            // Bottom Dock: Floating Cart Checkout Bar (with clear gap) + Curved Bottom Nav Bar
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (cart.items.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF261914),
                          borderRadius: BorderRadius.circular(24),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withOpacity(0.28),
                              blurRadius: 16,
                              offset: const Offset(0, 5),
                            ),
                          ],
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                '${cart.totalItemsCount} Item • ${CurrencyFormatter.format(cart.totalAmount)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.plusJakartaSans(
                                  color: Colors.white,
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            InkWell(
                              borderRadius: BorderRadius.circular(16),
                              onTap: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    settings: const RouteSettings(
                                      name: '/kasir-cart',
                                    ),
                                    builder: (_) => const CartCheckoutScreen(),
                                  ),
                                );
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF7E6CE),
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      'Lihat Keranjang',
                                      style: GoogleFonts.plusJakartaSans(
                                        color: AppColors.espressoDark,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    const Icon(
                                      Icons.arrow_forward_rounded,
                                      size: 15,
                                      color: AppColors.espressoDark,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  Container(
                    padding: const EdgeInsets.fromLTRB(10, 8, 10, 14),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(24),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.06),
                          blurRadius: 16,
                          offset: const Offset(0, -3),
                        ),
                      ],
                    ),
                    child: SafeArea(
                      top: false,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceAround,
                        children: [
                          _buildNavItem(
                            icon: Icons.home_outlined,
                            selectedIcon: Icons.home_rounded,
                            label: 'Beranda',
                            isSelected: _navIndex == 0,
                            onTap: () => setState(() => _navIndex = 0),
                          ),
                          _buildNavItem(
                            icon: Icons.point_of_sale_outlined,
                            selectedIcon: Icons.point_of_sale_rounded,
                            label: 'Kasir',
                            isSelected: _navIndex == 1,
                            onTap: () => setState(() => _navIndex = 1),
                          ),
                          _buildNavItem(
                            icon: Icons.receipt_long_outlined,
                            selectedIcon: Icons.receipt_long_rounded,
                            label: 'Antrean',
                            isSelected: _navIndex == 2,
                            badgeCount: activeOrdersCount,
                            onTap: _openAntrean,
                          ),
                          _buildNavItem(
                            icon: Icons.bar_chart_rounded,
                            selectedIcon: Icons.bar_chart_rounded,
                            label: 'Laporan',
                            isSelected: _navIndex == 3,
                            onTap: () => _openKasirReport(),
                          ),
                          _buildNavItem(
                            icon: Icons.settings_outlined,
                            selectedIcon: Icons.settings_rounded,
                            label: 'Pengaturan',
                            isSelected: _navIndex == 4,
                            onTap: () {
                              if (auth.currentProfile?.isAdmin == true) {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => const AdminSettingsTab(),
                                  ),
                                );
                              } else {
                                showKasirProfileMenuSheet(context, auth: auth);
                              }
                            },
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
      ),
    );
  }

  // Horizontal Category Pill Item
  Widget _buildPillChip({
    required String label,
    required String? categoryId,
    required String? activeCategoryId,
  }) {
    final isSelected = activeCategoryId == categoryId;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () {
          setState(() {
            _selectedCategoryId = categoryId;
          });
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
          decoration: BoxDecoration(
            color: isSelected
                ? AppColors.activePillCream
                : Colors.white, // Active cream, Inactive white
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isSelected
                  ? AppColors.activePillCream
                  : const Color(0xFFE5E7EB),
              width: 1,
            ),
            boxShadow: [
              if (!isSelected)
                BoxShadow(
                  color: Colors.black.withOpacity(0.02),
                  blurRadius: 4,
                  offset: const Offset(0, 1),
                ),
            ],
          ),
          child: Text(
            label,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12.5,
              fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
              color: isSelected
                  ? AppColors.espressoDark
                  : AppColors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }

  // 2-Column Product Card (Matching Image 2)
  Widget _buildProductCard(
    BuildContext context,
    ProductModel product,
    CartProvider cart,
  ) {
    final isSoldOut = product.isOutOfStock || !product.isActive;
    final inCartCount = cart.items
        .where((i) => i.productId == product.id)
        .fold(0, (sum, i) => sum + i.quantity);

    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: isSoldOut
          ? null
          : () {
              // Open modifier sheet for options or direct add
              showModalBottomSheet(
                context: context,
                isScrollControlled: true,
                backgroundColor: Colors.transparent,
                builder: (_) => ItemModifierSheet(product: product),
              );
            },
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: inCartCount > 0
                ? AppColors.warmCaramel.withOpacity(0.5)
                : const Color(0xFFECECEC),
            width: inCartCount > 0 ? 1.5 : 1,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.04),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Product Image Container with Star Badge
            Expanded(
              flex: 11,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: ClipRRect(
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(19),
                      ),
                      child: Container(
                        color: const Color(0xFFF4F0EA),
                        child: AdminProductImage(
                          imageUrl: product.imageUrl,
                          width: double.infinity,
                          height: double.infinity,
                          borderRadius: 0,
                        ),
                      ),
                    ),
                  ),

                  // Star Badge on Top-Left (Matching Image 2)
                  Positioned(
                    top: 8,
                    left: 8,
                    child: Container(
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFF7E6),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: const Color(0xFFFFD591),
                          width: 1,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.08),
                            blurRadius: 4,
                            offset: const Offset(0, 1),
                          ),
                        ],
                      ),
                      child: const Center(
                        child: Icon(
                          Icons.star_rounded,
                          size: 17,
                          color: Color(0xFFFA8C16),
                        ),
                      ),
                    ),
                  ),

                  // Sold out overlay
                  if (isSoldOut)
                    Positioned.fill(
                      child: Container(
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.55),
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(19),
                          ),
                        ),
                        alignment: Alignment.center,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.berryRed,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            'HABIS',
                            style: GoogleFonts.plusJakartaSans(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ),

                  // In Cart Quantity Badge
                  if (inCartCount > 0)
                    Positioned(
                      top: 8,
                      right: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.espressoDark,
                          borderRadius: BorderRadius.circular(12),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withOpacity(0.15),
                              blurRadius: 6,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: Text(
                          '$inCartCount x',
                          style: GoogleFonts.plusJakartaSans(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),

            // Product Details (Matching Image 2 typography & layout)
            Expanded(
              flex: 10,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Product Name (Bold)
                        Text(
                          product.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        // Subtitle / Variant (Muted grey)
                        Text(
                          product.description ?? 'Pilihan favorit pelanggan',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11,
                            color: AppColors.textMuted,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),

                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Price (Bold)
                        Text(
                          CurrencyFormatter.format(product.price),
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: AppColors.espressoDark,
                          ),
                        ),
                        const SizedBox(height: 2),
                        // Stock Indicator (Matching Image 2: "Stok : 12 porsi")
                        Text(
                          product.trackStock
                              ? 'Stok : ${product.stock} porsi'
                              : 'Stok : Tersedia',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 10.5,
                            color: product.isLowStock
                                ? AppColors.amberOrange
                                : AppColors.textMuted,
                            fontWeight: product.isLowStock
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                      ],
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

  // Bottom Nav Bar Item (Matching Screenshot)
  Widget _buildNavItem({
    required IconData icon,
    required IconData selectedIcon,
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
    int badgeCount = 0,
  }) {
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Icon(
                    isSelected ? selectedIcon : icon,
                    size: 24,
                    color: isSelected
                        ? const Color(0xFF261914)
                        : const Color(0xFF8C8C8C),
                  ),
                  if (badgeCount > 0)
                    Positioned(
                      top: -4,
                      right: -7,
                      child: Container(
                        padding: const EdgeInsets.all(3),
                        decoration: const BoxDecoration(
                          color: Color(
                            0xFFE86328,
                          ), // Orange badge matching screenshot
                          shape: BoxShape.circle,
                        ),
                        constraints: const BoxConstraints(
                          minWidth: 16,
                          minHeight: 16,
                        ),
                        child: Text(
                          '$badgeCount',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 10.5,
                  fontWeight: isSelected ? FontWeight.w800 : FontWeight.w500,
                  color: isSelected
                      ? const Color(0xFF261914)
                      : const Color(0xFF8C8C8C),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
