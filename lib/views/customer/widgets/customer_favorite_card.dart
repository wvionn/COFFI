import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../models/product_model.dart';
import 'customer_product_customization_sheet.dart';
import 'favorite_heart_button.dart';

class CustomerFavoriteCard extends StatelessWidget {
  final ProductModel product;
  final VoidCallback? onAddToCart;
  final VoidCallback? onTap;

  const CustomerFavoriteCard({
    super.key,
    required this.product,
    this.onAddToCart,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isOutOfStock = product.trackStock && product.stock <= 0;
    return Container(
      width: 168,
      margin: const EdgeInsets.only(right: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: const Color(0xFFEADBCE),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF38220F).withOpacity(0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(22),
        child: InkWell(
          onTap: onTap ?? () => CustomerProductCustomizationSheet.show(context, product),
          borderRadius: BorderRadius.circular(22),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Product Image + Love Favorite Toggle
                Expanded(
                  child: Stack(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: SizedBox(
                          width: double.infinity,
                          height: double.infinity,
                          child: _buildImage(product.imageUrl),
                        ),
                      ),
                      Positioned(
                        top: 6,
                        right: 6,
                        child: FavoriteHeartButton(
                          productId: product.id,
                          productName: product.name,
                          size: 28,
                          iconSize: 16,
                        ),
                      ),
                      if (isOutOfStock)
                        Positioned(
                          top: 6,
                          left: 6,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFEE2E2),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              'HABIS',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                                color: const Color(0xFF991B1B),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),

                const SizedBox(height: 10),

                // Title
                Text(
                  product.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.2,
                    color: AppColors.textPrimary,
                  ),
                ),

                const SizedBox(height: 3),

                // Subtitle / Ingredients
                Text(
                  product.description ?? 'Specialty Blend',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: AppColors.textMuted,
                  ),
                ),

                const SizedBox(height: 8),

                // Bottom Row: Price (Single Line, Never Broken!) & Plus Button
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    // Clean Price Formatting (Fixed Figma bug)
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          CurrencyFormatter.formatRupiah(product.price),
                          maxLines: 1,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 14,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -0.2,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),

                    // Circular Plus Button (44x44 tap target around 32x32 circle)
                    Semantics(
                      button: true,
                      enabled: !isOutOfStock,
                      label: isOutOfStock
                          ? '${product.name} stok habis'
                          : 'Pilih opsi dan tambah ${product.name}',
                      child: MouseRegion(
                        cursor: isOutOfStock
                            ? SystemMouseCursors.forbidden
                            : SystemMouseCursors.click,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          // Swallow taps when disabled so they don't bubble to the card InkWell.
                          onTap: isOutOfStock ? () {} : null,
                          child: InkWell(
                            onTap: isOutOfStock
                                ? null
                                : (onAddToCart ??
                                      () => CustomerProductCustomizationSheet
                                          .show(context, product)),
                            borderRadius: BorderRadius.circular(22),
                            child: SizedBox(
                              width: 44,
                              height: 44,
                              child: Center(
                                child: Container(
                                  width: 32,
                                  height: 32,
                                  decoration: BoxDecoration(
                                    color: isOutOfStock
                                        ? const Color(0xFFE5E7EB)
                                        : AppColors.figmaCoffee,
                                    shape: BoxShape.circle,
                                  ),
                                  child: Center(
                                    child: Icon(
                                      Icons.add_rounded,
                                      color: isOutOfStock
                                          ? const Color(0xFF4B5563)
                                          : Colors.white,
                                      size: 20,
                                    ),
                                  ),
                                ),
                              ),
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
        ),
      ),
    );
  }

  Widget _buildImage(String? url) {
    if (url == null || url.isEmpty) {
      return Container(
        color: AppColors.figmaSoftCream,
        child: const Icon(Icons.coffee_rounded, color: AppColors.figmaHazelnut, size: 28),
      );
    }

    if (url.startsWith('assets/')) {
      return Image.asset(
        url,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => Container(
          color: AppColors.figmaSoftCream,
          child: const Icon(Icons.coffee_rounded, color: AppColors.figmaHazelnut, size: 28),
        ),
      );
    }

    return Image.network(
      url,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => Container(
        color: AppColors.figmaSoftCream,
        child: const Icon(Icons.coffee_rounded, color: AppColors.figmaHazelnut, size: 28),
      ),
    );
  }
}
