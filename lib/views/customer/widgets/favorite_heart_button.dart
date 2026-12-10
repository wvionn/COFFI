import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/constants/app_colors.dart';
import '../../../providers/menu_provider.dart';

class FavoriteHeartButton extends StatelessWidget {
  final String productId;
  final String productName;
  final double size;
  final double iconSize;

  const FavoriteHeartButton({
    super.key,
    required this.productId,
    required this.productName,
    this.size = 28,
    this.iconSize = 16,
  });

  @override
  Widget build(BuildContext context) {
    final isFavorite = context.select<MenuProvider, bool>(
      (menu) => menu.isFavorite(productId),
    );

    return Semantics(
      button: true,
      toggled: isFavorite,
      label: isFavorite
          ? 'Hapus $productName dari favorit'
          : 'Tambah $productName ke favorit',
      child: Material(
        color: Colors.white.withOpacity(0.92),
        shape: const CircleBorder(),
        elevation: 2,
        shadowColor: Colors.black.withOpacity(0.16),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: () async {
            final added = await context.read<MenuProvider>().toggleFavorite(
              productId,
            );
            if (!context.mounted) return;
            ScaffoldMessenger.of(context).hideCurrentSnackBar();
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  added
                      ? '$productName ditambahkan ke menu favorit'
                      : '$productName dihapus dari menu favorit',
                ),
                duration: const Duration(seconds: 1),
                backgroundColor: added
                    ? AppColors.berryRed
                    : AppColors.figmaCoffee,
                behavior: SnackBarBehavior.floating,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            );
          },
          child: Tooltip(
            message: isFavorite ? 'Hapus dari Favorit' : 'Tambah Menu Favorit',
            child: SizedBox(
              width: size,
              height: size,
              child: Icon(
                isFavorite
                    ? Icons.favorite_rounded
                    : Icons.favorite_border_rounded,
                color: isFavorite ? AppColors.berryRed : AppColors.figmaCoffee,
                size: iconSize,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
