import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/utils/currency_formatter.dart';
import '../../../models/product_model.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/menu_provider.dart';
import '../../../providers/order_provider.dart';
import '../../../services/avatar_picker.dart';
import '../../../services/store_settings_service.dart';
import '../../auth/welcome_screen.dart';
import '../widgets/customer_product_customization_sheet.dart';
import '../widgets/favorite_heart_button.dart';
import '../widgets/user_avatar_widget.dart';
import 'customer_orders_tab.dart';

class CustomerProfileTab extends StatelessWidget {
  final VoidCallback? onNavigateToOrders;
  final VoidCallback? onNavigateToMenu;

  const CustomerProfileTab({
    super.key,
    this.onNavigateToOrders,
    this.onNavigateToMenu,
  });

  static String cleanDisplayName(String? rawName) {
    if (rawName == null || rawName.trim().isEmpty) {
      return 'Pelanggan Tamu';
    }
    final sanitized = rawName
        .replaceAll(
          RegExp(r'\s*\((Pelanggan|Guest)\)\s*', caseSensitive: false),
          ' ',
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return sanitized.isEmpty ? 'Pelanggan Tamu' : sanitized;
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final orderProvider = context.watch<OrderProvider>();
    final menuProvider = context.watch<MenuProvider>();
    final profile = auth.currentProfile;
    final bottomInset = MediaQuery.of(context).padding.bottom;

    final displayName = cleanDisplayName(profile?.fullName);
    final emailText = (profile?.email?.trim().isNotEmpty == true)
        ? profile!.email!.trim()
        : 'guest@coffi.com';
    final phoneText = profile?.phone?.trim();
    final hasPhone = phoneText != null && phoneText.isNotEmpty;

    final customerOrders = orderProvider.getCustomerOrders(
      customerId: profile?.id,
      customerName: profile?.fullName,
      customerEmail: profile?.email,
    );
    final favoriteCount = menuProvider.favoriteProducts.length;
    final outletName = StoreSettingsService.instance.outletName;

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: EdgeInsets.fromLTRB(20, 14, 20, 110 + bottomInset),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Profil Saya',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 24,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.4,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 16),

          // Profile Header Card + Mini Stats Bar
          Container(
            decoration: BoxDecoration(
              color: AppColors.cardSurface,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: AppColors.borderSubtle, width: 1.2),
              boxShadow: [
                BoxShadow(
                  color: AppColors.espressoDark.withOpacity(0.05),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              children: [
                Stack(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 18, 52, 16),
                      child: Row(
                        children: [
                          Container(
                            width: 60,
                            height: 60,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: AppColors.borderSubtle,
                                width: 2,
                              ),
                            ),
                            child: ClipOval(
                              child: UserAvatarWidget(
                                avatarUrl: profile?.avatarUrl,
                                displayName: displayName,
                                size: 60,
                              ),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  displayName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 17.5,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  emailText,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 12.5,
                                    color: AppColors.textMuted,
                                  ),
                                ),
                                const SizedBox(height: 5),
                                Row(
                                  children: [
                                    Icon(
                                      Icons.phone_outlined,
                                      size: 13.5,
                                      color: hasPhone
                                          ? AppColors.figmaCoffee
                                          : AppColors.textMuted,
                                    ),
                                    const SizedBox(width: 5),
                                    Expanded(
                                      child: Text(
                                        hasPhone
                                            ? phoneText
                                            : 'No. HP belum diatur',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 12,
                                          fontWeight: hasPhone
                                              ? FontWeight.w600
                                              : FontWeight.w500,
                                          color: hasPhone
                                              ? AppColors.textSecondary
                                              : AppColors.textMuted,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    Positioned(
                      top: 12,
                      right: 12,
                      child: Material(
                        color: AppColors.figmaSoftCream,
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          key: const ValueKey('profile_card_edit_button'),
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => _showEditProfileSheet(context, auth),
                          child: const Tooltip(
                            message: 'Edit Profil',
                            child: Padding(
                              padding: EdgeInsets.all(8),
                              child: Icon(
                                Icons.edit_outlined,
                                size: 18,
                                color: AppColors.figmaCoffee,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),

                const Divider(height: 1, color: AppColors.divider),

                // Mini Stats Bar (2 columns with thin vertical divider)
                IntrinsicHeight(
                  child: Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          borderRadius: const BorderRadius.only(
                            bottomLeft: Radius.circular(22),
                          ),
                          onTap: () => _openOrders(context),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: 13,
                              horizontal: 12,
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    '${customerOrders.length} Pesanan',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.figmaCoffee,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Total Pesanan',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      Container(
                        width: 1,
                        margin: const EdgeInsets.symmetric(vertical: 10),
                        color: AppColors.divider,
                      ),
                      Expanded(
                        child: InkWell(
                          borderRadius: const BorderRadius.only(
                            bottomRight: Radius.circular(22),
                          ),
                          onTap: () => _showFavoritesSheet(context),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: 13,
                              horizontal: 12,
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    '$favoriteCount Menu',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.figmaCoffee,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Menu Favorit',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.textMuted,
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
              ],
            ),
          ),

          const SizedBox(height: 22),

          // Group 1: AKTIVITAS SAYA
          _buildSectionHeader('AKTIVITAS SAYA'),
          const SizedBox(height: 10),
          _buildGroupCard(
            children: [
              _buildMenuTile(
                icon: Icons.receipt_long_outlined,
                title: 'Riwayat Pesanan',
                subtitle: customerOrders.isEmpty
                    ? 'Lihat status dan histori pesananmu'
                    : '${customerOrders.length} riwayat transaksi tercatat',
                onTap: () => _openOrders(context),
              ),
              const Divider(height: 1, color: AppColors.divider),
              _buildMenuTile(
                icon: Icons.favorite_border,
                title: 'Menu Favorit',
                subtitle: favoriteCount == 0
                    ? 'Belum ada menu favorit tersimpan'
                    : '$favoriteCount menu kopi & pastry disukai',
                onTap: () => _showFavoritesSheet(context),
              ),
            ],
          ),

          const SizedBox(height: 20),

          // Group 2: PENGATURAN & BANTUAN
          _buildSectionHeader('PENGATURAN & BANTUAN'),
          const SizedBox(height: 10),
          _buildGroupCard(
            children: [
              _buildMenuTile(
                icon: Icons.person_outline,
                title: 'Edit Profil & No. HP',
                subtitle: hasPhone
                    ? '$displayName • $phoneText'
                    : 'Atur nama tampilan & nomor WhatsApp',
                onTap: () => _showEditProfileSheet(context, auth),
              ),
              const Divider(height: 1, color: AppColors.divider),
              _buildMenuTile(
                icon: Icons.lock_outline,
                title: 'Ubah Kata Sandi',
                subtitle: 'Jaga keamanan akun dengan kata sandi baru',
                onTap: () => _showChangePasswordSheet(context, auth),
              ),
              const Divider(height: 1, color: AppColors.divider),
              _buildMenuTile(
                icon: Icons.storefront_outlined,
                title: 'Lokasi & Jam Buka Cafe',
                subtitle: '$outletName • Buka 08:00 - 22:00 WIB',
                onTap: () => _showCafeLocationSheet(context, outletName),
              ),
            ],
          ),

          const SizedBox(height: 20),

          // Group 3: AKSI AKUN (Terpisah di bawah)
          _buildSectionHeader('AKSI AKUN'),
          const SizedBox(height: 10),
          Container(
            decoration: BoxDecoration(
              color: AppColors.cardSurface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: AppColors.berryRed.withOpacity(0.26),
                width: 1.2,
              ),
              boxShadow: [
                BoxShadow(
                  color: AppColors.berryRed.withOpacity(0.04),
                  blurRadius: 8,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(20),
              child: InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () => _confirmLogout(context, auth),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: AppColors.berryRed.withOpacity(0.1),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.logout,
                          color: AppColors.berryRed,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          'Keluar Akun',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                            color: AppColors.berryRed,
                          ),
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        color: AppColors.berryRed.withOpacity(0.6),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          const SizedBox(height: 24),

          // Footer Versi Aplikasi
          Center(
            child: Text(
              'COFFI App • Versi 1.0.0',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: AppColors.textMuted,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(String title) {
    return Text(
      title,
      style: GoogleFonts.plusJakartaSans(
        fontSize: 11,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.8,
        color: AppColors.figmaHazelnut,
      ),
    );
  }

  Widget _buildGroupCard({required List<Widget> children}) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.cardSurface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.borderSubtle, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: AppColors.espressoDark.withOpacity(0.03),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Column(children: children),
      ),
    );
  }

  Widget _buildMenuTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: AppColors.figmaSoftCream,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: AppColors.figmaCoffee, size: 20),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const Icon(
                Icons.chevron_right_rounded,
                color: AppColors.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openOrders(BuildContext context) {
    if (onNavigateToOrders != null) {
      onNavigateToOrders!.call();
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          backgroundColor: AppColors.figmaCreamBg,
          appBar: AppBar(
            backgroundColor: AppColors.figmaCreamBg,
            elevation: 0,
            foregroundColor: AppColors.figmaCoffee,
          ),
          body: SafeArea(
            child: CustomerOrdersTab(
              onGoToMenu: () => Navigator.pop(context),
            ),
          ),
        ),
      ),
    );
  }

  void _showFavoritesSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return Consumer<MenuProvider>(
          builder: (ctx, menu, _) {
            final favorites = menu.favoriteProducts;
            return Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(ctx).size.height * 0.78,
              ),
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 10),
                  Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                      color: const Color(0xFFE5DDD5),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 12, 10),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: AppColors.figmaSoftCream,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(
                            Icons.favorite_rounded,
                            color: AppColors.figmaRedPin,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Menu Favorit Saya',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              Text(
                                '${favorites.length} menu pilihan tersimpan',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 12,
                                  color: AppColors.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1, color: AppColors.divider),
                  if (favorites.isEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 32, 24, 34),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(18),
                            decoration: const BoxDecoration(
                              color: AppColors.figmaSoftCream,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.favorite_border_rounded,
                              size: 40,
                              color: AppColors.figmaHazelnut,
                            ),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            'Belum Ada Menu Favorit',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Tap ikon hati di kartu menu untuk menyimpan kopi atau pastry favoritmu.',
                            textAlign: TextAlign.center,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12.5,
                              color: AppColors.textMuted,
                            ),
                          ),
                          const SizedBox(height: 18),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.figmaCoffee,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20,
                                vertical: 11,
                              ),
                            ),
                            onPressed: () {
                              Navigator.pop(ctx);
                              onNavigateToMenu?.call();
                            },
                            icon: const Icon(Icons.coffee_rounded, size: 18),
                            label: Text(
                              'Jelajahi Menu',
                              style: GoogleFonts.plusJakartaSans(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                        itemCount: favorites.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (_, index) {
                          final product = favorites[index];
                          return _FavoriteSheetTile(
                            product: product,
                            onTap: () {
                              Navigator.pop(ctx);
                              CustomerProductCustomizationSheet.show(
                                context,
                                product,
                              );
                            },
                          );
                        },
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _showEditProfileSheet(BuildContext context, AuthProvider auth) {
    final profile = auth.currentProfile;
    final nameController = TextEditingController(
      text: cleanDisplayName(profile?.fullName) == 'Pelanggan Tamu'
          ? ''
          : cleanDisplayName(profile?.fullName),
    );
    final phoneController = TextEditingController(text: profile?.phone ?? '');
    String? selectedAvatarUrl = profile?.avatarUrl;
    bool avatarChanged = false;
    bool avatarCleared = false;
    bool isPickingAvatar = false;
    String? errorMsg;
    bool isSaving = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            Future<void> handlePickAvatar() async {
              if (isSaving || isPickingAvatar) return;
              setSheetState(() {
                isPickingAvatar = true;
                errorMsg = null;
              });
              try {
                final rawBytes = await AvatarPickerService.pickImageBytes();
                if (!ctx.mounted) return;
                if (rawBytes == null || rawBytes.isEmpty) {
                  setSheetState(() => isPickingAvatar = false);
                  return;
                }
                final encoded = AvatarPickerService.encodeAvatarDataUrl(
                  rawBytes,
                );
                if (!ctx.mounted) return;
                if (encoded == null) {
                  setSheetState(() {
                    isPickingAvatar = false;
                    errorMsg =
                        'Format gambar tidak didukung. Pilih file JPG atau PNG.';
                  });
                  return;
                }
                setSheetState(() {
                  selectedAvatarUrl = encoded;
                  avatarChanged = true;
                  avatarCleared = false;
                  isPickingAvatar = false;
                });
              } catch (_) {
                if (!ctx.mounted) return;
                setSheetState(() {
                  isPickingAvatar = false;
                  errorMsg =
                      'Gagal membaca file gambar. Coba pilih foto lain.';
                });
              }
            }

            return AnimatedPadding(
              duration: const Duration(milliseconds: 150),
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(ctx).viewInsets.bottom,
              ),
              child: Container(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 42,
                          height: 4,
                          margin: const EdgeInsets.only(bottom: 14),
                          decoration: BoxDecoration(
                            color: const Color(0xFFE5DDD5),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Edit Profil',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close_rounded),
                            onPressed: () => Navigator.pop(ctx),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Center(
                        child: Column(
                          children: [
                            Tooltip(
                              message: 'Pilih foto profil baru',
                              child: InkWell(
                                key: const ValueKey('edit_profile_avatar_tap'),
                                borderRadius: BorderRadius.circular(44),
                                onTap: (isSaving || isPickingAvatar)
                                    ? null
                                    : handlePickAvatar,
                                child: Padding(
                                  padding: const EdgeInsets.all(4),
                                  child: Stack(
                                    children: [
                                      Container(
                                        width: 76,
                                        height: 76,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: AppColors.figmaSoftCream,
                                          border: Border.all(
                                            color: AppColors.borderSubtle,
                                            width: 2,
                                          ),
                                        ),
                                        child: ClipOval(
                                          child: isPickingAvatar
                                              ? const Center(
                                                  child: SizedBox(
                                                    width: 22,
                                                    height: 22,
                                                    child:
                                                        CircularProgressIndicator(
                                                          strokeWidth: 2.2,
                                                          color: AppColors
                                                              .figmaCoffee,
                                                        ),
                                                  ),
                                                )
                                              : UserAvatarWidget(
                                                  avatarUrl: selectedAvatarUrl,
                                                  displayName: cleanDisplayName(
                                                    profile?.fullName,
                                                  ),
                                                  size: 76,
                                                ),
                                        ),
                                      ),
                                      Positioned(
                                        right: 0,
                                        bottom: 0,
                                        child: Container(
                                          padding: const EdgeInsets.all(6),
                                          decoration: BoxDecoration(
                                            color: AppColors.figmaCoffee,
                                            shape: BoxShape.circle,
                                            border: Border.all(
                                              color: Colors.white,
                                              width: 2,
                                            ),
                                          ),
                                          child: const Icon(
                                            Icons.camera_alt_outlined,
                                            color: Colors.white,
                                            size: 14,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              alignment: WrapAlignment.center,
                              spacing: 8,
                              children: [
                                TextButton.icon(
                                  style: TextButton.styleFrom(
                                    foregroundColor: AppColors.figmaCoffee,
                                    minimumSize: const Size(44, 36),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 6,
                                    ),
                                  ),
                                  onPressed: (isSaving || isPickingAvatar)
                                      ? null
                                      : handlePickAvatar,
                                  icon: const Icon(
                                    Icons.photo_library_outlined,
                                    size: 16,
                                  ),
                                  label: Text(
                                    isPickingAvatar
                                        ? 'Memproses foto...'
                                        : 'Ganti Foto Profil',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                if (selectedAvatarUrl != null &&
                                    selectedAvatarUrl!.trim().isNotEmpty)
                                  TextButton.icon(
                                    style: TextButton.styleFrom(
                                      foregroundColor: AppColors.berryRed,
                                      minimumSize: const Size(44, 36),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 6,
                                      ),
                                    ),
                                    onPressed: (isSaving || isPickingAvatar)
                                        ? null
                                        : () {
                                            setSheetState(() {
                                              selectedAvatarUrl = null;
                                              avatarChanged = true;
                                              avatarCleared = true;
                                              errorMsg = null;
                                            });
                                          },
                                    icon: const Icon(
                                      Icons.delete_outline_rounded,
                                      size: 16,
                                    ),
                                    label: Text(
                                      'Hapus Foto',
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Nama Lengkap',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        key: const ValueKey('edit_profile_name_field'),
                        controller: nameController,
                        textCapitalization: TextCapitalization.words,
                        decoration: InputDecoration(
                          hintText: 'Masukkan nama Anda',
                          filled: true,
                          fillColor: AppColors.oatMilkFoam,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: const BorderSide(
                              color: AppColors.figmaFieldBorder,
                            ),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: const BorderSide(
                              color: AppColors.figmaFieldBorder,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        'Nomor WhatsApp / HP',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        key: const ValueKey('edit_profile_phone_field'),
                        controller: phoneController,
                        keyboardType: TextInputType.phone,
                        decoration: InputDecoration(
                          hintText: 'Contoh: 081234567890',
                          filled: true,
                          fillColor: AppColors.oatMilkFoam,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: const BorderSide(
                              color: AppColors.figmaFieldBorder,
                            ),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: const BorderSide(
                              color: AppColors.figmaFieldBorder,
                            ),
                          ),
                        ),
                      ),
                      if (errorMsg != null) ...[
                        const SizedBox(height: 10),
                        Text(
                          errorMsg!,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppColors.berryRed,
                          ),
                        ),
                      ],
                      const SizedBox(height: 20),
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.figmaCoffee,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          onPressed: isSaving
                              ? null
                              : () async {
                                  final cleanName = cleanDisplayName(
                                    nameController.text,
                                  );
                                  if (nameController.text.trim().isEmpty) {
                                    setSheetState(
                                      () => errorMsg =
                                          'Nama lengkap wajib diisi.',
                                    );
                                    return;
                                  }
                                  setSheetState(() {
                                    errorMsg = null;
                                    isSaving = true;
                                  });
                                  final ok = await auth.updateProfile(
                                    fullName: cleanName,
                                    phone: phoneController.text.trim(),
                                    avatarUrl: avatarChanged && !avatarCleared
                                        ? selectedAvatarUrl
                                        : null,
                                    clearAvatar: avatarCleared,
                                  );
                                  if (!ctx.mounted) return;
                                  setSheetState(() => isSaving = false);
                                  if (ok) {
                                    Navigator.pop(ctx);
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(context)
                                        ..hideCurrentSnackBar()
                                        ..showSnackBar(
                                          const SnackBar(
                                            content: Text(
                                              'Profil berhasil diperbarui!',
                                            ),
                                            backgroundColor:
                                                AppColors.matchaGreen,
                                          ),
                                        );
                                    }
                                  } else {
                                    setSheetState(
                                      () => errorMsg =
                                          auth.errorMessage ??
                                          'Gagal memperbarui profil.',
                                    );
                                  }
                                },
                          child: Text(
                            isSaving ? 'Menyimpan...' : 'Simpan Perubahan',
                            style: GoogleFonts.plusJakartaSans(
                              fontWeight: FontWeight.w800,
                              fontSize: 14.5,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showChangePasswordSheet(BuildContext context, AuthProvider auth) {
    final currentCtrl = TextEditingController();
    final newCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    bool obscureNew = true;
    bool obscureConfirm = true;
    bool isSaving = false;
    String? errorMsg;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return AnimatedPadding(
              duration: const Duration(milliseconds: 150),
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(ctx).viewInsets.bottom,
              ),
              child: Container(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 42,
                          height: 4,
                          margin: const EdgeInsets.only(bottom: 14),
                          decoration: BoxDecoration(
                            color: const Color(0xFFE5DDD5),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Ubah Kata Sandi',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close_rounded),
                            onPressed: () => Navigator.pop(ctx),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Kata Sandi Saat Ini',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        key: const ValueKey('change_pw_current_field'),
                        controller: currentCtrl,
                        obscureText: true,
                        decoration: InputDecoration(
                          hintText: 'Masukkan kata sandi saat ini',
                          filled: true,
                          fillColor: AppColors.oatMilkFoam,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: const BorderSide(
                              color: AppColors.figmaFieldBorder,
                            ),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: const BorderSide(
                              color: AppColors.figmaFieldBorder,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Kata Sandi Baru',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        key: const ValueKey('change_pw_new_field'),
                        controller: newCtrl,
                        obscureText: obscureNew,
                        decoration: InputDecoration(
                          hintText: 'Minimal 6 karakter',
                          filled: true,
                          fillColor: AppColors.oatMilkFoam,
                          suffixIcon: IconButton(
                            icon: Icon(
                              obscureNew
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                            onPressed: () =>
                                setSheetState(() => obscureNew = !obscureNew),
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: const BorderSide(
                              color: AppColors.figmaFieldBorder,
                            ),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: const BorderSide(
                              color: AppColors.figmaFieldBorder,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Konfirmasi Kata Sandi Baru',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        key: const ValueKey('change_pw_confirm_field'),
                        controller: confirmCtrl,
                        obscureText: obscureConfirm,
                        decoration: InputDecoration(
                          hintText: 'Ulangi kata sandi baru',
                          filled: true,
                          fillColor: AppColors.oatMilkFoam,
                          suffixIcon: IconButton(
                            icon: Icon(
                              obscureConfirm
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                            onPressed: () => setSheetState(
                              () => obscureConfirm = !obscureConfirm,
                            ),
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: const BorderSide(
                              color: AppColors.figmaFieldBorder,
                            ),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: const BorderSide(
                              color: AppColors.figmaFieldBorder,
                            ),
                          ),
                        ),
                      ),
                      if (errorMsg != null) ...[
                        const SizedBox(height: 10),
                        Text(
                          errorMsg!,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppColors.berryRed,
                          ),
                        ),
                      ],
                      const SizedBox(height: 20),
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.figmaCoffee,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          onPressed: isSaving
                              ? null
                              : () async {
                                  if (newCtrl.text.trim().length < 6) {
                                    setSheetState(
                                      () => errorMsg =
                                          'Kata sandi baru minimal 6 karakter.',
                                    );
                                    return;
                                  }
                                  if (newCtrl.text != confirmCtrl.text) {
                                    setSheetState(
                                      () => errorMsg =
                                          'Konfirmasi kata sandi tidak cocok.',
                                    );
                                    return;
                                  }
                                  setSheetState(() {
                                    errorMsg = null;
                                    isSaving = true;
                                  });
                                  final ok = await auth.changePassword(
                                    currentPassword: currentCtrl.text,
                                    newPassword: newCtrl.text,
                                  );
                                  if (!ctx.mounted) return;
                                  setSheetState(() => isSaving = false);
                                  if (ok) {
                                    Navigator.pop(ctx);
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(context)
                                        ..hideCurrentSnackBar()
                                        ..showSnackBar(
                                          const SnackBar(
                                            content: Text(
                                              'Kata sandi berhasil diperbarui!',
                                            ),
                                            backgroundColor:
                                                AppColors.matchaGreen,
                                          ),
                                        );
                                    }
                                  } else {
                                    setSheetState(
                                      () => errorMsg =
                                          auth.errorMessage ??
                                          'Gagal mengubah kata sandi.',
                                    );
                                  }
                                },
                          child: Text(
                            isSaving ? 'Menyimpan...' : 'Simpan Kata Sandi',
                            style: GoogleFonts.plusJakartaSans(
                              fontWeight: FontWeight.w800,
                              fontSize: 14.5,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showCafeLocationSheet(BuildContext context, String outletName) {
    const whatsappNumber = '0812-3456-7890';
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 26),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 42,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE5DDD5),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(9),
                      decoration: BoxDecoration(
                        color: AppColors.figmaSoftCream,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.storefront_rounded,
                        color: AppColors.figmaCoffee,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            outletName,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 17.5,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          Text(
                            'Self-Service Specialty Cafe',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12,
                              color: AppColors.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                _buildInfoRow(
                  Icons.location_on_outlined,
                  'Alamat Outlet',
                  'Jl. Ahmad Yani No. 42, Bekasi Selatan, Kota Bekasi 17141',
                ),
                const SizedBox(height: 12),
                _buildInfoRow(
                  Icons.schedule_rounded,
                  'Jam Operasional',
                  'Senin - Minggu • 08:00 - 22:00 WIB',
                ),
                const SizedBox(height: 12),
                _buildInfoRow(
                  Icons.chat_outlined,
                  'WhatsApp Layanan Pelanggan',
                  whatsappNumber,
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.figmaWhatsAppGreen,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: () async {
                      await Clipboard.setData(
                        const ClipboardData(text: whatsappNumber),
                      );
                      if (!ctx.mounted) return;
                      Navigator.pop(ctx);
                      if (context.mounted) {
                        ScaffoldMessenger.of(context)
                          ..hideCurrentSnackBar()
                          ..showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Nomor WhatsApp $whatsappNumber disalin. Hubungi barista kami kapan saja!',
                              ),
                              backgroundColor: AppColors.figmaCoffee,
                            ),
                          );
                      }
                    },
                    icon: const Icon(Icons.chat_rounded, size: 19),
                    label: Text(
                      'Hubungi WhatsApp ($whatsappNumber)',
                      style: GoogleFonts.plusJakartaSans(
                        fontWeight: FontWeight.w800,
                        fontSize: 13.5,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildInfoRow(IconData icon, String label, String value) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.oatMilkFoam,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 19, color: AppColors.figmaCoffee),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textMuted,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmLogout(BuildContext context, AuthProvider auth) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          'Keluar Akun',
          style: GoogleFonts.plusJakartaSans(
            fontWeight: FontWeight.w800,
            color: AppColors.textPrimary,
          ),
        ),
        content: Text(
          'Apakah Anda yakin ingin keluar dari akun ini?',
          style: GoogleFonts.plusJakartaSans(
            fontSize: 13.5,
            color: AppColors.textSecondary,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, false),
            child: Text(
              'Batal',
              style: GoogleFonts.plusJakartaSans(
                fontWeight: FontWeight.w700,
                color: AppColors.textSecondary,
              ),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.berryRed,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: () => Navigator.pop(dialogCtx, true),
            child: Text(
              'Keluar',
              style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true) return;
    await auth.logout();
    if (context.mounted) {
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => const WelcomeScreen()),
        (r) => false,
      );
    }
  }
}

class _FavoriteSheetTile extends StatelessWidget {
  final ProductModel product;
  final VoidCallback onTap;

  const _FavoriteSheetTile({required this.product, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.oatMilkFoam,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  width: 56,
                  height: 56,
                  child: (product.imageUrl ?? '').startsWith('assets/')
                      ? Image.asset(
                          product.imageUrl!,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Image.asset(
                            'assets/images/products/coffi_aren.png',
                            fit: BoxFit.cover,
                          ),
                        )
                      : Image.asset(
                          'assets/images/products/coffi_aren.png',
                          fit: BoxFit.cover,
                        ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      product.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      CurrencyFormatter.formatRupiah(product.price),
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppColors.figmaCoffee,
                      ),
                    ),
                  ],
                ),
              ),
              FavoriteHeartButton(
                productId: product.id,
                productName: product.name,
                size: 32,
                iconSize: 18,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
