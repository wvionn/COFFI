import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/constants/app_colors.dart';
import '../../core/utils/currency_formatter.dart';
import '../../models/order_model.dart';
import '../../models/product_model.dart';
import '../../providers/cart_provider.dart';
import '../../providers/menu_provider.dart';
import '../../providers/order_provider.dart';
import 'kasir_orders_tracking_screen.dart';
import 'widgets/kasir_profile_menu_sheet.dart';

class _LastScannedEntry {
  final String productId;
  final String productName;
  final double price;

  const _LastScannedEntry({
    required this.productId,
    required this.productName,
    required this.price,
  });
}

class KasirBarcodeScannerScreen extends StatefulWidget {
  const KasirBarcodeScannerScreen({super.key});

  static String skuForIndex(int index) =>
      'CF-${(index + 1).toString().padLeft(3, '0')}';

  @override
  State<KasirBarcodeScannerScreen> createState() =>
      KasirBarcodeScannerScreenState();
}

class KasirBarcodeScannerScreenState extends State<KasirBarcodeScannerScreen>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  MobileScannerController? _scannerController;
  late final AnimationController _scanLineController;
  late final Animation<double> _scanLineAlignY;

  bool _torchOn = false;
  bool _isCameraPaused = false;
  bool _isModalOpen = false;
  bool _scanSoundEnabled = true;

  DateTime? _lastCameraScanTime;
  String? _lastCameraScanValue;
  String? _errorFeedback;
  _LastScannedEntry? _lastScanned;
  Timer? _feedbackTimer;

  bool get _supportsLiveCamera {
    if (kIsWeb) return true;
    if (Platform.environment.containsKey('FLUTTER_TEST')) return false;
    return Platform.isAndroid || Platform.isIOS || Platform.isMacOS;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scanLineController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1700),
    )..repeat(reverse: true);
    _scanLineAlignY = Tween<double>(begin: -0.78, end: 0.78).animate(
      CurvedAnimation(parent: _scanLineController, curve: Curves.easeInOut),
    );
    _loadDevicePrefs();

    if (_supportsLiveCamera) {
      _scannerController = MobileScannerController(
        detectionSpeed: DetectionSpeed.normal,
        facing: CameraFacing.back,
      );
    }
  }

  Future<void> _loadDevicePrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      setState(() {
        _scanSoundEnabled =
            prefs.getBool(KasirDevicePrefs.scanSoundKey) ?? true;
      });
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_supportsLiveCamera || _scannerController == null) return;
    switch (state) {
      case AppLifecycleState.inactive:
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        _pauseCamera();
      case AppLifecycleState.resumed:
        if (!_isModalOpen) {
          _resumeCamera();
        }
    }
  }

  Future<void> _pauseCamera() async {
    _scanLineController.stop();
    if (!_isCameraPaused && mounted) {
      setState(() => _isCameraPaused = true);
    }
    if (_supportsLiveCamera && _scannerController != null) {
      try {
        await _scannerController!.pause();
      } catch (_) {}
    }
  }

  Future<void> _resumeCamera() async {
    if (!_scanLineController.isAnimating) {
      _scanLineController.repeat(reverse: true);
    }
    if (_isCameraPaused && mounted) {
      setState(() => _isCameraPaused = false);
    }
    if (_supportsLiveCamera && _scannerController != null) {
      try {
        await _scannerController!.start();
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _feedbackTimer?.cancel();
    _scanLineController.dispose();
    _scannerController?.dispose();
    super.dispose();
  }

  void _onCameraDetect(BarcodeCapture capture) {
    if (_isCameraPaused || _isModalOpen) return;
    final raw = capture.barcodes.isNotEmpty
        ? capture.barcodes.first.rawValue
        : null;
    if (raw == null || raw.trim().isEmpty) return;

    final now = DateTime.now();
    if (_lastCameraScanValue == raw &&
        _lastCameraScanTime != null &&
        now.difference(_lastCameraScanTime!) <
            const Duration(milliseconds: 1600)) {
      return;
    }
    _lastCameraScanValue = raw;
    _lastCameraScanTime = now;

    processBarcode(raw);
  }

  /// Matches scanned barcode/SKU/ID and automatically adds +1 to cart/menu order.
  void processBarcode(String rawInput) {
    final code = rawInput.trim();
    if (code.isEmpty || !mounted) return;

    final menu = context.read<MenuProvider>();
    final cart = context.read<CartProvider>();
    final orderProvider = context.read<OrderProvider>();
    final normalized = code.toLowerCase();

    // 1. Prioritize exact match on custom product barcode / SKU
    ProductModel? matchedProduct = menu.products.cast<ProductModel?>().firstWhere(
      (p) =>
          p != null &&
          p.barcode != null &&
          p.barcode!.trim().isNotEmpty &&
          p.barcode!.trim().toLowerCase() == normalized,
      orElse: () => null,
    );

    // 2. Fallback to generated SKU (CF-001...), ID, or exact Name
    if (matchedProduct == null) {
      for (int i = 0; i < menu.products.length; i++) {
        final p = menu.products[i];
        final sku = KasirBarcodeScannerScreen.skuForIndex(i).toLowerCase();
        if (sku == normalized ||
            p.id.toLowerCase() == normalized ||
            p.name.toLowerCase() == normalized) {
          matchedProduct = p;
          break;
        }
      }
    }

    matchedProduct ??= menu.products.cast<ProductModel?>().firstWhere(
      (p) =>
          p != null &&
          (p.name.toLowerCase().contains(normalized) ||
              p.id.toLowerCase().contains(normalized)),
      orElse: () => null,
    );

    if (matchedProduct != null) {
      final product = matchedProduct;
      if (product.isOutOfStock || !product.isActive) {
        if (_scanSoundEnabled) HapticFeedback.heavyImpact();
        _showErrorFeedback('${product.name} sedang habis / nonaktif');
        return;
      }

      if (_scanSoundEnabled) {
        HapticFeedback.lightImpact();
        SystemSound.play(SystemSoundType.click);
      }

      cart.addItem(product: product, quantity: 1);
      _feedbackTimer?.cancel();
      setState(() {
        _errorFeedback = null;
        _lastScanned = _LastScannedEntry(
          productId: product.id,
          productName: product.name,
          price: product.price,
        );
      });
      _feedbackTimer = Timer(const Duration(seconds: 5), () {
        if (mounted) setState(() => _lastScanned = null);
      });
      return;
    }

    // Fallback: match order invoice barcode for quick queue check
    final stripped = normalized.replaceFirst('#', '');
    final OrderModel? matchedOrder = orderProvider.orders
        .cast<OrderModel?>()
        .firstWhere(
          (o) =>
              o != null &&
              (o.invoiceNumber.toLowerCase().replaceFirst('#', '') ==
                      stripped ||
                  o.invoiceNumber.toLowerCase().contains(stripped) ||
                  o.id.toLowerCase() == stripped),
          orElse: () => null,
        );

    if (matchedOrder != null) {
      if (_scanSoundEnabled) HapticFeedback.mediumImpact();
      setState(() => _errorFeedback = null);
      _showScannedOrderSheet(matchedOrder);
      return;
    }

    if (_scanSoundEnabled) HapticFeedback.vibrate();
    _showErrorFeedback('Barcode "$code" tidak ditemukan di menu');
  }

  void _showErrorFeedback(String message) {
    _feedbackTimer?.cancel();
    setState(() {
      _lastScanned = null;
      _errorFeedback = message;
    });
    _feedbackTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _errorFeedback = null);
    });
  }

  void _undoLastScanned() {
    final last = _lastScanned;
    if (last == null) return;
    _feedbackTimer?.cancel();
    context.read<CartProvider>().undoProductAddition(
          productId: last.productId,
          quantity: 1,
        );
    setState(() => _lastScanned = null);
  }

  Future<void> _showScannedOrderSheet(OrderModel order) async {
    _isModalOpen = true;
    await _pauseCamera();
    if (!mounted) return;

    await showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: SafeArea(
          top: false,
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
                'Struk / Invoice Terdeteksi',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: const Color(0xFF4A2E21),
                ),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFFAF6F0),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFEFE5DB)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      order.invoiceNumber,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: const Color(0xFF2B1B12),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Pelanggan: ${order.customerName?.isNotEmpty == true ? order.customerName : "Pelanggan"} • Status: ${order.status.toUpperCase()}',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        color: const Color(0xFF8C7262),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Total: ${CurrencyFormatter.format(order.totalAmount)}',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: const Color(0xFF4A2E21),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const KasirOrdersTrackingScreen(),
                      ),
                    );
                  },
                  icon: const Icon(Icons.receipt_long_rounded, size: 18),
                  label: const Text('Buka Antrean Pesanan'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF4A2E21),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    _isModalOpen = false;
    if (mounted) await _resumeCamera();
  }

  @override
  Widget build(BuildContext context) {
    final cart = context.watch<CartProvider>();

    return Scaffold(
      backgroundColor: const Color(0xFF140F0D),
      appBar: AppBar(
        backgroundColor: const Color(0xFF261914),
        foregroundColor: Colors.white,
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Scan Barcode',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 16.5,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
            Text(
              'Otomatis masuk ke menu pesanan kasir',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 11,
                color: const Color(0xFFD6C3B4),
              ),
            ),
          ],
        ),
        actions: [
          if (_supportsLiveCamera && _scannerController != null) ...[
            IconButton(
              tooltip: _torchOn ? 'Matikan Flash' : 'Nyalakan Flash',
              onPressed: () async {
                await _scannerController?.toggleTorch();
                if (mounted) setState(() => _torchOn = !_torchOn);
              },
              icon: Icon(
                _torchOn ? Icons.flash_on_rounded : Icons.flash_off_rounded,
                color: _torchOn ? const Color(0xFFFDE68A) : Colors.white,
              ),
            ),
            IconButton(
              tooltip: 'Ganti Kamera',
              onPressed: () => _scannerController?.switchCamera(),
              icon: const Icon(Icons.cameraswitch_rounded, color: Colors.white),
            ),
          ],
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Full-screen Camera Viewfinder
          if (_supportsLiveCamera && _scannerController != null)
            MobileScanner(
              controller: _scannerController!,
              onDetect: _onCameraDetect,
              errorBuilder: (_, _) => _buildCameraPlaceholder(
                'Kamera tidak tersedia atau izin kamera belum diberikan.',
              ),
            )
          else
            _buildCameraPlaceholder(
              'Arahkan kamera ke barcode produk untuk otomatis menambahkan ke menu pesanan.',
            ),

          // Centered Scan Frame Overlay
          Center(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final boxWidth =
                    (constraints.maxWidth * 0.68).clamp(180.0, 270.0);
                final boxHeight =
                    (constraints.maxHeight * 0.28).clamp(110.0, 175.0);

                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: boxWidth,
                      height: boxHeight,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(
                          color: _isCameraPaused
                              ? const Color(0xFFFDE68A).withOpacity(0.45)
                              : const Color(0xFFFDE68A),
                          width: 2.5,
                        ),
                        color: Colors.black.withOpacity(
                          _isCameraPaused ? 0.42 : 0.12,
                        ),
                      ),
                      child: AnimatedBuilder(
                        animation: _scanLineAlignY,
                        builder: (context, child) {
                          return Align(
                            alignment: Alignment(0, _scanLineAlignY.value),
                            child: child,
                          );
                        },
                        child: Container(
                          height: 2.5,
                          margin: const EdgeInsets.symmetric(horizontal: 14),
                          decoration: BoxDecoration(
                            color: _isCameraPaused
                                ? Colors.white38
                                : const Color(0xFFEF4444),
                            borderRadius: BorderRadius.circular(2),
                            boxShadow: _isCameraPaused
                                ? null
                                : [
                                    BoxShadow(
                                      color: const Color(0xFFEF4444)
                                          .withOpacity(0.65),
                                      blurRadius: 8,
                                      spreadRadius: 1,
                                    ),
                                  ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withOpacity(0.62),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Text(
                        _isCameraPaused
                            ? 'Kamera dijeda'
                            : 'Arahkan kamera ke barcode produk',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),

          // Minimal Floating Status & Done Bar at Bottom
          Positioned(
            left: 16,
            right: 16,
            bottom: 18,
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_errorFeedback != null)
                    _buildErrorPill(_errorFeedback!)
                  else if (_lastScanned != null)
                    _buildSuccessPill(_lastScanned!),

                  if (cart.totalItemsCount > 0) ...[
                    const SizedBox(height: 10),
                    _buildDoneToMenuBar(context, cart),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCameraPlaceholder(String text) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF281D18), Color(0xFF140F0D)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
      alignment: Alignment.topCenter,
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: GoogleFonts.plusJakartaSans(
          fontSize: 12,
          color: const Color(0xFFD6C3B4),
        ),
      ),
    );
  }

  Widget _buildSuccessPill(_LastScannedEntry scan) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF14532D).withOpacity(0.94),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF4ADE80).withOpacity(0.5)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.check_circle_rounded,
            size: 19,
            color: Color(0xFF86EFAC),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Otomatis ditambah ke menu',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFFBBF7D0),
                  ),
                ),
                Text(
                  '+1 ${scan.productName} • ${CurrencyFormatter.format(scan.price)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: _undoLastScanned,
            style: TextButton.styleFrom(
              foregroundColor: Colors.white,
              backgroundColor: Colors.white.withOpacity(0.16),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: Text(
              'Undo',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorPill(String message) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF991B1B).withOpacity(0.94),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.error_outline_rounded,
            color: Colors.white,
            size: 18,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDoneToMenuBar(BuildContext context, CartProvider cart) {
    return SizedBox(
      width: double.infinity,
      height: 48,
      child: ElevatedButton(
        onPressed: () => Navigator.pop(context),
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFF261914),
          foregroundColor: Colors.white,
          elevation: 6,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: const Color(0xFFF7E6CE).withOpacity(0.35)),
          ),
        ),
        child: Row(
          children: [
            const Icon(
              Icons.shopping_bag_rounded,
              size: 18,
              color: Color(0xFFF7E6CE),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  '${cart.totalItemsCount} Item Masuk • Kembali ke Menu',
                  maxLines: 1,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            const Icon(
              Icons.check_rounded,
              size: 18,
              color: Color(0xFFF7E6CE),
            ),
          ],
        ),
      ),
    );
  }
}
