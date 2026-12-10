import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import '../../core/constants/app_colors.dart';
import '../../core/utils/currency_formatter.dart';
import '../../models/product_model.dart';
import '../../providers/menu_provider.dart';

class DapurSoldOutScreen extends StatefulWidget {
  const DapurSoldOutScreen({super.key});

  @override
  State<DapurSoldOutScreen> createState() => _DapurSoldOutScreenState();
}

class _DapurSoldOutScreenState extends State<DapurSoldOutScreen> {
  final TextEditingController _searchController = TextEditingController();
  final Set<String> _togglingIds = <String>{};
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _handleToggle(
    MenuProvider menu,
    ProductModel product,
    bool nextActive,
  ) async {
    if (_togglingIds.contains(product.id)) return;
    setState(() => _togglingIds.add(product.id));
    final ok = await menu.toggleSoldOut(product.id, !nextActive);
    if (!mounted) return;
    setState(() => _togglingIds.remove(product.id));

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? (nextActive
                      ? '${product.name} diaktifkan kembali (Tersedia).'
                      : '${product.name} ditandai HABIS (Mode 86).')
                : 'Gagal memperbarui status ${product.name}. Coba lagi.',
          ),
          backgroundColor: ok
              ? (nextActive ? AppColors.matchaGreen : AppColors.roastedCoffee)
              : AppColors.berryRed,
          duration: const Duration(seconds: 2),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final menu = context.watch<MenuProvider>();
    final filtered =
        (_query.isEmpty
                ? List<ProductModel>.from(menu.products)
                : menu.products
                      .where(
                        (p) =>
                            p.name.toLowerCase().contains(_query.toLowerCase()),
                      )
                      .toList())
          ..sort((a, b) {
            final nameCmp = a.name.toLowerCase().compareTo(
              b.name.toLowerCase(),
            );
            return nameCmp != 0 ? nameCmp : a.id.compareTo(b.id);
          });

    return Scaffold(
      backgroundColor: AppColors.oatMilkFoam,
      appBar: AppBar(
        title: const Text('STATUS MENU (MODE 86)'),
        actions: [
          IconButton(
            tooltip: 'Muat ulang daftar menu',
            icon: menu.isLoading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.espressoDark,
                    ),
                  )
                : const Icon(Icons.refresh_rounded),
            onPressed: menu.isLoading ? null : () => menu.refreshProducts(),
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            color: AppColors.creamLatte.withOpacity(0.5),
            child: Row(
              children: [
                const Icon(Icons.info_outline, color: AppColors.roastedCoffee),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Matikan saklar jika bahan baku habis. Status otomatis tersinkron ke layar kasir & pelanggan agar menu tidak dapat dipesan.',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.espressoDark,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: TextField(
              controller: _searchController,
              onChanged: (val) => setState(() => _query = val.trim()),
              style: GoogleFonts.plusJakartaSans(
                fontSize: 13.5,
                color: AppColors.textPrimary,
              ),
              decoration: InputDecoration(
                hintText: 'Cari nama menu...',
                hintStyle: GoogleFonts.plusJakartaSans(
                  fontSize: 13,
                  color: AppColors.textMuted,
                ),
                prefixIcon: const Icon(
                  Icons.search_rounded,
                  color: AppColors.textMuted,
                  size: 20,
                ),
                suffixIcon: _query.isNotEmpty
                    ? IconButton(
                        tooltip: 'Hapus pencarian',
                        icon: const Icon(
                          Icons.close_rounded,
                          size: 18,
                          color: AppColors.textMuted,
                        ),
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _query = '');
                        },
                      )
                    : null,
                filled: true,
                fillColor: Colors.white,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(color: AppColors.borderSubtle),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(color: AppColors.borderSubtle),
                ),
              ),
            ),
          ),
          Expanded(
            child: menu.isLoading && menu.products.isEmpty
                ? const Center(
                    child: CircularProgressIndicator(
                      color: AppColors.roastedCoffee,
                    ),
                  )
                : RefreshIndicator(
                    color: AppColors.roastedCoffee,
                    onRefresh: () => menu.refreshProducts(),
                    child: filtered.isEmpty
                        ? ListView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            children: [
                              SizedBox(
                                height:
                                    MediaQuery.of(context).size.height * 0.45,
                                child: Center(
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      const Icon(
                                        Icons.inventory_2_outlined,
                                        size: 48,
                                        color: AppColors.textMuted,
                                      ),
                                      const SizedBox(height: 10),
                                      Text(
                                        _query.isNotEmpty
                                            ? 'Menu "$_query" tidak ditemukan'
                                            : 'Belum ada data menu',
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          )
                        : ListView.separated(
                            key: const PageStorageKey('dapur_mode_86_list'),
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: const EdgeInsets.all(16),
                            itemCount: filtered.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 8),
                            itemBuilder: (context, index) {
                              final product = filtered[index];
                              final isOutOfStock =
                                  product.trackStock && product.stock <= 0;
                              final isAvailable =
                                  product.isActive && !isOutOfStock;
                              final isBusy = _togglingIds.contains(product.id);

                              final String statusBadgeLabel = !product.isActive
                                  ? 'Mode 86 (Nonaktif)'
                                  : (isOutOfStock ? 'Stok Habis (0)' : 'Aktif');
                              final Color statusBadgeBg = isAvailable
                                  ? const Color(0xFFECFDF5)
                                  : (isOutOfStock && product.isActive
                                        ? const Color(0xFFFFFBEB)
                                        : const Color(0xFFFEF2F2));
                              final Color statusBadgeText = isAvailable
                                  ? const Color(0xFF065F46)
                                  : (isOutOfStock && product.isActive
                                        ? const Color(0xFF92400E)
                                        : const Color(0xFF991B1B));

                              return Container(
                                key: ValueKey(product.id),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 12,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: isAvailable
                                        ? AppColors.borderSubtle
                                        : AppColors.berryRed.withOpacity(0.4),
                                    width: isAvailable ? 1 : 1.5,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 44,
                                      height: 44,
                                      decoration: BoxDecoration(
                                        color: AppColors.creamLatte
                                            .withOpacity(0.4),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: const Icon(
                                        Icons.coffee,
                                        color: AppColors.roastedCoffee,
                                      ),
                                    ),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            product.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: GoogleFonts.plusJakartaSans(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w700,
                                              color: isAvailable
                                                  ? AppColors.espressoDark
                                                  : AppColors.textMuted,
                                              decoration: isAvailable
                                                  ? null
                                                  : TextDecoration.lineThrough,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Wrap(
                                            crossAxisAlignment:
                                                WrapCrossAlignment.center,
                                            spacing: 6,
                                            runSpacing: 4,
                                            children: [
                                              Text(
                                                '${CurrencyFormatter.format(product.price)} • Stok: ${product.stock}',
                                                style:
                                                    GoogleFonts.plusJakartaSans(
                                                      fontSize: 12,
                                                      color: AppColors
                                                          .textSecondary,
                                                    ),
                                              ),
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 7,
                                                      vertical: 2,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: statusBadgeBg,
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                ),
                                                child: Text(
                                                  statusBadgeLabel,
                                                  style:
                                                      GoogleFonts.plusJakartaSans(
                                                        fontSize: 10.5,
                                                        fontWeight:
                                                            FontWeight.w800,
                                                        color: statusBadgeText,
                                                      ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    isBusy
                                        ? const SizedBox(
                                            width: 24,
                                            height: 24,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              color: AppColors.roastedCoffee,
                                            ),
                                          )
                                        : Switch(
                                            activeColor: AppColors.matchaGreen,
                                            inactiveThumbColor:
                                                AppColors.berryRed,
                                            inactiveTrackColor: AppColors
                                                .berryRed
                                                .withOpacity(0.2),
                                            value: product.isActive,
                                            onChanged: (val) => _handleToggle(
                                              menu,
                                              product,
                                              val,
                                            ),
                                          ),
                                  ],
                                ),
                              );
                            },
                          ),
                  ),
          ),
        ],
      ),
    );
  }
}
