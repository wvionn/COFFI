import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class _BannerItem {
  final String tag;
  final String title;
  final String subtitle;
  final String imageAsset;
  final Alignment imageAlignment;
  final Color tint;

  const _BannerItem({
    required this.tag,
    required this.title,
    required this.subtitle,
    required this.imageAsset,
    required this.imageAlignment,
    required this.tint,
  });
}

/// Hero highlight carousel for the customer dashboard.
///
/// Each slide renders its own context-matched background asset cleanly behind
/// Flutter-rendered typography so contrast and copy stay sharp.
class PromoCarouselBanner extends StatefulWidget {
  final VoidCallback? onTap;

  const PromoCarouselBanner({super.key, this.onTap});

  @override
  State<PromoCarouselBanner> createState() => _PromoCarouselBannerState();
}

class _PromoCarouselBannerState extends State<PromoCarouselBanner> {
  static const double _bannerHeight = 176;
  static const double _shadowRoom = 14;

  static const List<_BannerItem> _items = [
    _BannerItem(
      tag: 'BEST SELLER',
      title: 'Signature Coffee',
      subtitle: 'Racikan espresso pilihan untuk temani harimu.',
      imageAsset: 'assets/images/banner_signature_coffee.jpg',
      imageAlignment: Alignment.centerRight,
      tint: Color(0xFFB45309),
    ),
    _BannerItem(
      tag: 'FRESH BAKED',
      title: 'Pastry Hangat Setiap Hari',
      subtitle: 'Pasangan pas untuk kopi sore dengan Almond Croissant.',
      imageAsset: 'assets/images/banner_fresh_pastry.jpg',
      imageAlignment: Alignment.centerRight,
      tint: Color(0xFFD97706),
    ),
    _BannerItem(
      tag: 'LEBIH CEPAT',
      title: 'Pesan Tanpa Antre',
      subtitle: 'Order langsung dari aplikasi, ambil saat nomor dipanggil.',
      imageAsset: 'assets/images/banner_order_fast.jpg',
      imageAlignment: Alignment.centerRight,
      tint: Color(0xFF0D9488),
    ),
  ];

  int _activePage = 0;
  final PageController _pageController = PageController();

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: _bannerHeight + _shadowRoom * 2,
      child: PageView.builder(
        controller: _pageController,
        itemCount: _items.length,
        onPageChanged: (index) => setState(() => _activePage = index),
        itemBuilder: (context, index) => Padding(
          // Vertical room keeps the drop shadow from being clipped by PageView.
          padding: const EdgeInsets.symmetric(
            horizontal: 20,
            vertical: _shadowRoom,
          ),
          child: _buildCard(_items[index]),
        ),
      ),
    );
  }

  Widget _buildCard(_BannerItem item) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF38220F).withOpacity(0.16),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Material(
          color: const Color(0xFF2B1810),
          child: InkWell(
            onTap: widget.onTap,
            child: Stack(
              fit: StackFit.expand,
              children: [
                // Context-matched background photo (falls back to a warm gradient).
                Image.asset(
                  item.imageAsset,
                  fit: BoxFit.cover,
                  alignment: item.imageAlignment,
                  errorBuilder: (_, __, ___) => const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topRight,
                        end: Alignment.bottomLeft,
                        colors: [
                          Color(0xFFC77D2E),
                          Color(0xFF7A4318),
                          Color(0xFF2B1810),
                        ],
                      ),
                    ),
                  ),
                ),

                // Left-to-right scrim so overlaid text stays crisp and legible.
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                      colors: [
                        Colors.black.withOpacity(0.68),
                        Colors.black.withOpacity(0.24),
                        Colors.transparent,
                      ],
                      stops: const [0.0, 0.56, 1.0],
                    ),
                  ),
                ),

                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: item.tint,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          item.tag,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.5,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      const Spacer(),
                      Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.4,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Padding(
                        padding: const EdgeInsets.only(right: 56),
                        child: Text(
                          item.subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            height: 1.35,
                            color: Colors.white.withOpacity(0.9),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: List.generate(_items.length, (i) {
                          final active = _activePage == i;
                          return AnimatedContainer(
                            duration: const Duration(milliseconds: 250),
                            margin: const EdgeInsets.only(right: 5),
                            width: active ? 22 : 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: active
                                  ? Colors.white
                                  : Colors.white.withOpacity(0.45),
                              borderRadius: BorderRadius.circular(3),
                            ),
                          );
                        }),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
