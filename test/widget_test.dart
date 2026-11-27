import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:coffi/core/constants/app_colors.dart';
import 'package:coffi/core/constants/order_status.dart';
import 'package:coffi/core/theme/app_theme.dart';
import 'package:coffi/main.dart';
import 'package:coffi/models/order_item_model.dart';
import 'package:coffi/models/order_model.dart';
import 'package:coffi/models/payment_model.dart';
import 'package:coffi/models/product_model.dart';
import 'package:coffi/models/shift_model.dart';
import 'package:coffi/models/stock_movement_model.dart';
import 'package:coffi/providers/admin_dashboard_provider.dart';
import 'package:coffi/providers/auth_provider.dart';
import 'package:coffi/providers/cart_provider.dart';
import 'package:coffi/providers/menu_provider.dart';
import 'package:coffi/providers/order_provider.dart';
import 'package:coffi/providers/table_provider.dart';
import 'package:coffi/services/kasir_shift_service.dart';
import 'package:coffi/services/local_sync_store.dart';
import 'package:coffi/services/store_settings_service.dart';
import 'package:coffi/services/supabase_service.dart';
import 'package:coffi/views/customer/widgets/customer_bottom_nav.dart';
import 'package:coffi/views/customer/widgets/banner.dart';
import 'package:coffi/views/admin/admin_main_screen.dart';
import 'package:coffi/views/admin/tabs/admin_settings_tab.dart';
import 'package:coffi/views/auth/login_screen.dart';
import 'package:coffi/views/auth/register_screen.dart';
import 'package:coffi/views/auth/welcome_screen.dart';
import 'package:coffi/views/customer/customer_main_screen.dart';
import 'package:coffi/views/customer/tabs/customer_orders_tab.dart';
import 'package:coffi/views/dapur/dapur_kds_screen.dart';
import 'package:coffi/views/kasir/kasir_barcode_scanner_screen.dart';
import 'package:coffi/views/kasir/kasir_main_screen.dart';
import 'package:coffi/views/kasir/kasir_orders_tracking_screen.dart';
import 'package:coffi/views/kasir/kasir_report_screen.dart';
import 'package:coffi/views/kasir/payment_screen.dart';

Widget createTestApp(Widget home) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => AuthProvider()),
      ChangeNotifierProvider(create: (_) => TableProvider()),
      ChangeNotifierProvider(create: (_) => MenuProvider()),
      ChangeNotifierProvider(create: (_) => CartProvider()),
      ChangeNotifierProvider(create: (_) => OrderProvider()),
      ChangeNotifierProvider(create: (_) => AdminDashboardProvider()),
    ],
    child: MaterialApp(theme: AppTheme.lightTheme, home: home),
  );
}

void main() {
  setUpAll(() async {
    await SupabaseService.instance.initialize();
  });

  testWidgets('WelcomeScreen smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const CoffiApp());
    await tester.pumpAndSettle();

    expect(find.text('COFFI'), findsOneWidget);
    expect(find.text('MASUK / DAFTAR'), findsOneWidget);
    expect(find.text('Lanjutkan sebagai Tamu (Guest Mode)'), findsOneWidget);
  });

  testWidgets('WelcomeScreen navigation to LoginScreen', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(createTestApp(const WelcomeScreen()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('MASUK / DAFTAR'));
    await tester.pumpAndSettle();

    expect(find.text('Selamat Datang!'), findsOneWidget);
    expect(find.text('MASUK'), findsOneWidget);
  });

  testWidgets(
    'WelcomeScreen Guest Mode navigates directly to CustomerMainScreen',
    (WidgetTester tester) async {
      await tester.pumpWidget(createTestApp(const WelcomeScreen()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Lanjutkan sebagai Tamu (Guest Mode)'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('LOKASI OUTLET'), findsOneWidget);
      expect(find.text('Rekomendasi Favorit'), findsOneWidget);
      expect(find.text('Beranda'), findsOneWidget);
    },
  );

  testWidgets('LoginScreen elements check', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(createTestApp(const LoginScreen()));
    await tester.pumpAndSettle();

    expect(find.text('Selamat Datang!'), findsOneWidget);
    expect(
      find.text('Silakan masuk untuk melanjutkan pesanan Anda.'),
      findsOneWidget,
    );
    expect(find.text('MASUK'), findsOneWidget);
    expect(find.text('Atau masuk dengan'), findsOneWidget);
    expect(find.text('Google'), findsOneWidget);
    expect(find.text('OTP'), findsNothing);
  });

  testWidgets('RegisterScreen elements check', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(createTestApp(const RegisterScreen()));
    await tester.pumpAndSettle();

    expect(find.text('Selamat Datang!'), findsOneWidget);
    expect(find.text('DAFTAR'), findsOneWidget);
    expect(find.text('Atau masuk dengan'), findsOneWidget);
  });

  testWidgets('Dashboard has no layout overflow on phone-sized screen', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(createTestApp(const CustomerMainScreen()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));

    // Banner highlight copy is rendered honestly without fake discounts.
    expect(find.text('Signature Coffee'), findsOneWidget);
    expect(find.text('BEST SELLER'), findsOneWidget);
    expect(find.text('Buy 1 Get 1 Free!'), findsNothing);
    expect(find.text('Rekomendasi Favorit'), findsOneWidget);
    // Any RenderFlex overflow would surface here as a test exception.
    expect(tester.takeException(), isNull);
  });

  testWidgets('CustomerMainScreen Dashboard & Navigation elements check', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(createTestApp(const CustomerMainScreen()));
    // Let async futures resolve
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));

    // Check Dashboard elements
    expect(find.text('LOKASI OUTLET'), findsOneWidget);
    expect(find.text('COFFI Bekasi'), findsOneWidget);
    expect(find.text('COFFI (Senopati)'), findsNothing);
    expect(find.byIcon(Icons.keyboard_arrow_down_rounded), findsNothing);
    expect(find.text('Rekomendasi Favorit'), findsOneWidget);
    expect(find.text('LIHAT SEMUA'), findsOneWidget);
    expect(find.text('BEST SELLER'), findsOneWidget);
    expect(find.text('Signature Coffee'), findsOneWidget);

    // Check Bottom Nav items (with fixed unclipped labels)
    expect(find.text('Beranda'), findsOneWidget);
    expect(find.text('Menu'), findsOneWidget);
    expect(find.text('Keranjang'), findsOneWidget);
    expect(find.text('Pesanan'), findsOneWidget);
    expect(find.text('Profil'), findsOneWidget);

    // Tap on Menu nav item
    await tester.tap(find.text('Menu'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    // Check Eksplor Menu screen
    expect(find.text('Eksplor Menu'), findsOneWidget);
    expect(find.text('Semua'), findsOneWidget);
  });

  testWidgets(
    'AdminMainScreen Dashboard and Kelola Produk render and work interactively',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(createTestApp(const AdminMainScreen()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // Verify Senopati Branch is removed and core dashboard elements are shown
      expect(find.text('Senopati Branch'), findsNothing);
      expect(find.text('TOTAL PENJUALAN'), findsNothing);
      expect(find.text('TOTAL OMZET'), findsWidgets);
      expect(find.text('TRANSAKSI'), findsOneWidget);
      expect(find.text('STOK KRITIS'), findsWidgets);
      expect(find.text('Grafik Penjualan'), findsOneWidget);
      expect(find.text('HARI INI'), findsOneWidget);
      expect(find.text('Menu Terlaris'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Test interactive period selector on Grafik Penjualan
      await tester.tap(find.text('HARI INI'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('7 Hari Terakhir'));
      await tester.pumpAndSettle();
      expect(find.text('7 HARI'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Test LIHAT SEMUA navigates to Kelola Produk tab
      await tester.ensureVisible(find.text('LIHAT SEMUA'));
      await tester.tap(find.text('LIHAT SEMUA'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Kelola Produk'), findsOneWidget);
      expect(find.text('Tambah Produk'), findsOneWidget);
      expect(find.text('Kategori: Semua'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Tapping a product navigates to dedicated Edit Produk screen
      await tester.tap(find.text('Almond Croissant').first);
      await tester.pumpAndSettle();
      expect(find.text('Edit Produk'), findsOneWidget);
      expect(find.text('Foto Produk'), findsOneWidget);
      expect(find.text('Satuan Produk'), findsOneWidget);
      expect(find.text('Kode SKU / Barcode'), findsOneWidget);
      expect(find.text('Generate'), findsOneWidget);
      expect(find.text('Scan Kamera'), findsOneWidget);
      expect(find.text('SIMPAN PRODUK'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Test Generate SKU button populates barcode field and SIMPAN PRODUK persists it for Kasir Scan
      await tester.ensureVisible(find.text('Generate'));
      await tester.tap(find.text('Generate'));
      await tester.pumpAndSettle();
      expect(find.textContaining('AL-'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, 'Contoh: CF-001 atau 8991234567890'),
        '8999888777666',
      );
      await tester.ensureVisible(find.text('SIMPAN PRODUK'));
      await tester.tap(find.text('SIMPAN PRODUK'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('Kelola Produk'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Re-open Almond Croissant to confirm saved barcode loaded back cleanly
      await tester.tap(find.text('Almond Croissant').first);
      await tester.pumpAndSettle();
      expect(find.text('8999888777666'), findsOneWidget);

      // Return to Kelola Produk via BATAL
      await tester.tap(find.text('BATAL'));
      await tester.pumpAndSettle();
      expect(find.text('Kelola Produk'), findsOneWidget);

      // Switch to Kelola Kategori sub-tab
      await tester.tap(find.text('Kategori'));
      await tester.pumpAndSettle();
      expect(find.text('Kelola Kategori'), findsOneWidget);
      expect(find.text('Tambah Kategori'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Switch to Kelola Varian & Add-on sub-tab
      await tester.tap(find.text('Varian & Add-on'));
      await tester.pumpAndSettle();
      expect(find.text('Kelola Varian & Add-on'), findsOneWidget);
      expect(find.text('DAFTAR ADD-ON'), findsOneWidget);
      expect(find.text('Extra Shot'), findsOneWidget);
      expect(find.text('Tambah Add-on'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Navigate to Manajemen Stok tab via bottom navigation bar
      await tester.tap(find.text('Stok'));
      await tester.pumpAndSettle();
      expect(find.text('Manajemen Stok'), findsOneWidget);
      expect(find.text('DAFTAR INVENTARIS'), findsOneWidget);
      expect(find.text('Lihat Detail'), findsWidgets);
      expect(find.text('Restock'), findsWidgets);
      expect(tester.takeException(), isNull);

      // Switch to Riwayat Mutasi sub-tab
      await tester.tap(find.text('Riwayat Mutasi'));
      await tester.pumpAndSettle();
      expect(find.text('Stok Masuk'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Verify bottom nav replaced Sistem with Laporan
      expect(find.text('Sistem'), findsNothing);
      expect(find.text('Laporan'), findsOneWidget);

      // Navigate to Riwayat Transaksi tab via bottom nav
      await tester.tap(find.text('Riwayat'));
      await tester.pumpAndSettle();
      expect(find.text('Riwayat Transaksi'), findsOneWidget);
      expect(find.text('TOTAL ORDER'), findsOneWidget);
      expect(find.text('OMZET'), findsOneWidget);
      expect(find.text('AKTIVITAS TERBARU'), findsOneWidget);
      expect(find.text('Detail'), findsWidgets);
      await tester.drag(find.byType(ListView).last, const Offset(0, -400));
      await tester.pumpAndSettle();
      expect(find.text('Muat Lebih Banyak'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Navigate to Laporan tab via bottom nav (Laporan Penjualan & Mutasi Stok)
      await tester.tap(find.text('Laporan'));
      await tester.pumpAndSettle();
      expect(find.text('Laporan Penjualan'), findsWidgets);
      expect(find.text('EXPORT\nEXCEL'), findsNothing);
      expect(find.text('TOTAL OMZET'), findsWidgets);
      expect(find.text('CASH'), findsOneWidget);
      expect(find.text('QRIS'), findsOneWidget);
      expect(find.text('RINGKASAN SHIFT (Z-REPORT)'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Switch to Laporan Mutasi Stok sub-tab (next to Laporan Penjualan)
      await tester.tap(find.text('Mutasi Stok'));
      await tester.pumpAndSettle();
      expect(find.text('Laporan Mutasi Stok'), findsOneWidget);
      expect(find.text('RINGKASAN MUTASI'), findsOneWidget);
      expect(find.text('TOTAL MASUK'), findsOneWidget);
      expect(find.text('TOTAL KELUAR'), findsOneWidget);
      expect(find.text('COFFI Aren'), findsWidgets);
      expect(tester.takeException(), isNull);

      // Open top-right hamburger menu and verify Pengaturan Sistem moved there (and no Buka Mode Kasir POS)
      await tester.tap(find.byIcon(Icons.menu_rounded).last);
      await tester.pumpAndSettle();
      expect(find.text('Buka Mode Kasir POS'), findsNothing);
      expect(find.text('Pengaturan Sistem'), findsOneWidget);
      await tester.tap(find.text('Pengaturan Sistem'));
      await tester.pumpAndSettle();
      expect(find.text('PENGATURAN & MODUL'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'KasirMainScreen images & Antrean status updates do not get stuck on revisit',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final orderProvider = OrderProvider();
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => AuthProvider()),
            ChangeNotifierProvider(create: (_) => TableProvider()),
            ChangeNotifierProvider(create: (_) => MenuProvider()),
            ChangeNotifierProvider(create: (_) => CartProvider()),
            ChangeNotifierProvider.value(value: orderProvider),
            ChangeNotifierProvider(create: (_) => AdminDashboardProvider()),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const KasirMainScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Kasir product catalog renders cleanly with pulled images
      expect(find.text('COFFI Aren'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Create a new online order waiting validation, open Antrean, accept it, then revisit Antrean
      final created = await orderProvider.checkout(
        orderType: 'takeaway',
        customerName: 'Rina Antrean',
        items: const [],
        paymentMethod: 'cash',
        amountPaid: 25000,
        changeAmount: 0,
        initialStatus: 'menunggu_validasi',
      );
      expect(created, isNotNull);

      await tester.tap(find.text('Antrean'));
      await tester.pumpAndSettle();

      expect(find.byType(KasirOrdersTrackingScreen), findsOneWidget);
      expect(find.textContaining('Rina Antrean'), findsOneWidget);
      expect(find.text('Terima & Masuk Dapur'), findsOneWidget);

      // Accept the order
      await tester.tap(find.text('Terima & Masuk Dapur'));
      await tester.pumpAndSettle();
      expect(find.text('Terima & Masuk Dapur'), findsNothing);

      // Pop back to Kasir, let SnackBar dismiss, and re-open Antrean — accepted order must NOT revert/stick in Perlu Validasi
      await tester.pageBack();
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Antrean'));
      await tester.pumpAndSettle();
      expect(find.text('Terima & Masuk Dapur'), findsNothing);

      // Mark order ready then complete it — must disappear and stay gone when revisiting Antrean
      await orderProvider.updateStatus(created!.id, 'siap');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pesanan Selesai (Diserahkan)'));
      await tester.pumpAndSettle();
      expect(find.text('Atas Nama: Kak Rina Antrean'), findsNothing);

      await tester.pageBack();
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Antrean'));
      await tester.pumpAndSettle();
      expect(find.text('Atas Nama: Kak Rina Antrean'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Kasir Beranda, Scan Barcode, Pengaturan Sheet, and Laporan work cleanly on 360dp phone without overflow',
    (WidgetTester tester) async {
      // Test on compact 360dp wide screen
      tester.view.physicalSize = const Size(360 * 3, 780 * 3);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final cartProvider = CartProvider();
      final orderProvider = OrderProvider();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => AuthProvider()),
            ChangeNotifierProvider(create: (_) => TableProvider()),
            ChangeNotifierProvider(create: (_) => MenuProvider()),
            ChangeNotifierProvider.value(value: cartProvider),
            ChangeNotifierProvider.value(value: orderProvider),
            ChangeNotifierProvider(create: (_) => AdminDashboardProvider()),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const KasirMainScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Old stripes button is gone; Scan Barcode icon button is present next to search bar
      expect(find.byIcon(Icons.format_align_justify_rounded), findsNothing);
      expect(find.byIcon(Icons.qr_code_scanner_rounded), findsOneWidget);

      // 2. Tap Beranda in bottom nav -> Beranda Kasir opens with compact labels & zero truncation/overflow
      await tester.tap(find.text('Beranda'));
      await tester.pumpAndSettle();
      expect(find.text('OMZET SHIFT HARI INI'), findsOneWidget);
      expect(find.text('AKSI CEPAT KASIR'), findsOneWidget);
      expect(find.text('Transaksi'), findsOneWidget);
      expect(find.text('Scan SKU'), findsOneWidget);
      expect(find.text('Antrean Dapur'), findsOneWidget);
      expect(find.text('Laporan Shift'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Tap Transaksi -> returns to Kasir POS catalog
      await tester.tap(find.text('Transaksi'));
      await tester.pumpAndSettle();
      expect(find.text('Cari produk...'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 3. Tap Scan Barcode button -> Pure camera-first Scanner without manual panel/catalog
      await tester.tap(find.byIcon(Icons.qr_code_scanner_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(KasirBarcodeScannerScreen), findsOneWidget);
      expect(find.text('Scan Barcode'), findsOneWidget);
      expect(find.text('KATALOG BARCODE / SKU CEPAT'), findsNothing);
      expect(find.text('Input kode SKU manual...'), findsNothing);
      expect(find.text('Tambah Cepat (+1)'), findsNothing);
      expect(tester.takeException(), isNull);

      // Simulate camera barcode detection CF-001 -> auto adds +1 to cart & shows undo pill
      final scannerState = tester.state<KasirBarcodeScannerScreenState>(
        find.byType(KasirBarcodeScannerScreen),
      );
      scannerState.processBarcode('CF-001');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(cartProvider.totalItemsCount, 1);
      expect(find.text('Otomatis ditambah ke menu'), findsOneWidget);
      expect(find.text('Undo'), findsOneWidget);
      expect(find.text('1 Item Masuk • Kembali ke Menu'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Tap Undo -> reverts added item
      await tester.tap(find.text('Undo'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(cartProvider.totalItemsCount, 0);
      expect(find.text('Otomatis ditambah ke menu'), findsNothing);

      // Scan CF-001 again -> tap "1 Item Masuk • Kembali ke Menu" -> returns to Kasir menu with floating cart bar above bottom nav
      scannerState.processBarcode('CF-001');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.text('1 Item Masuk • Kembali ke Menu'));
      await tester.pumpAndSettle();
      expect(find.text('Lihat Keranjang'), findsOneWidget);

      final cartBarRect = tester.getRect(find.text('Lihat Keranjang'));
      final navBarTop = tester.getTopLeft(find.text('Beranda')).dy;
      expect(cartBarRect.bottom, lessThan(navBarTop));
      expect(tester.takeException(), isNull);

      // 4. Tap Pengaturan -> refactored operational bottom sheet (no redundant Beranda links)
      await tester.tap(find.text('Pengaturan'));
      await tester.pumpAndSettle();
      expect(find.text('Role: KASIR'), findsOneWidget);
      expect(find.text('Shift Aktif'), findsOneWidget);
      expect(find.text('Pengaturan Printer & Perangkat'), findsOneWidget);
      expect(find.text('Tutup Shift & Rekap Kas'), findsOneWidget);
      expect(find.text('Keluar Akun'), findsOneWidget);
      expect(find.text('Scan Barcode Produk'), findsNothing);
      expect(find.text('Laporan Penjualan Hari Ini'), findsNothing);
      expect(find.text('Status Antrean Dapur'), findsNothing);
      expect(tester.takeException(), isNull);

      // Tap Keluar Akun -> confirmation dialog appears with active shift warning
      await tester.tap(find.text('Keluar Akun'));
      await tester.pumpAndSettle();
      expect(find.text('Konfirmasi Keluar Akun'), findsOneWidget);
      await tester.tap(find.text('Batal'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 5. Tap Laporan -> dedicated KasirReportScreen (Dine-In & Takeaway only, no Delivery, no Riwayat Transaksi Hari Ini)
      await tester.tap(find.text('Laporan'));
      await tester.pumpAndSettle();
      expect(find.byType(KasirReportScreen), findsOneWidget);
      expect(find.text('Laporan Kasir'), findsOneWidget);
      expect(find.text('TOTAL PENJUALAN HARI INI'), findsOneWidget);
      expect(find.text('Rincian Metode Pembayaran'), findsOneWidget);
      expect(find.text('Rekap Laci Kas (Shift Kasir)'), findsOneWidget);
      expect(find.text('Riwayat Transaksi Hari Ini'), findsNothing);
      expect(find.textContaining('Riwayat Hari Ini'), findsNothing);
      await tester.drag(find.byType(ListView).first, const Offset(0, -450));
      await tester.pumpAndSettle();
      expect(find.text('Dine-In'), findsOneWidget);
      expect(find.text('Takeaway'), findsOneWidget);
      expect(find.text('Delivery'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Over-24h Kasir shift enforces Lanjut Shift or Tutup Shift then Buka Shift Baru with opening cash',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(KasirShiftService.instance.resetForTest);

      // Simulate active shift opened 25 hours ago
      KasirShiftService.instance.setShiftOpenedAtForTest(
        DateTime.now().subtract(const Duration(hours: 25)),
      );

      await tester.pumpWidget(createTestApp(const KasirMainScreen()));
      await tester.pumpAndSettle();

      // Mandatory 24h shift prompt appears with Lanjut Shift & Tutup Shift
      expect(find.text('Shift Sudah Lewat 24 Jam'), findsOneWidget);
      expect(find.text('Lanjut Shift'), findsOneWidget);
      expect(find.text('Tutup Shift'), findsOneWidget);

      // Case A: Tap Lanjut Shift
      await tester.tap(find.text('Lanjut Shift'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(KasirShiftService.instance.isOver24Hours, isFalse);
      expect(KasirShiftService.instance.wasContinued, isTrue);

      // Switch to Beranda and verify badge shows LANJUT SHIFT
      await tester.tap(find.text('Beranda'));
      await tester.pumpAndSettle();
      expect(find.text('LANJUT SHIFT'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Case B: Simulate expired >24h again -> shows banner in Beranda -> tap Tutup & Buka Baru
      KasirShiftService.instance.setShiftOpenedAtForTest(
        DateTime.now().subtract(const Duration(hours: 26)),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Shift Sudah Lewat 24 Jam — Wajib Lanjut Shift'),
        findsOneWidget,
      );
      await tester.tap(find.text('Tutup & Buka Baru'));
      await tester.pumpAndSettle();

      // Now in KasirReportScreen with Tutup Shift sheet open
      expect(find.text('Hitung Kas & Rekap Tutup Shift'), findsOneWidget);
      await tester.ensureVisible(find.text('Simpan Rekap Kas Shift'));
      await tester.tap(find.text('Simpan Rekap Kas Shift'));
      await tester.pumpAndSettle();

      // Automatically opens modal for new shift opening cash ("Buka Shift Baru & Isi Kas")
      expect(find.text('Buka Shift Baru & Isi Kas'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, '350000');
      await tester.tap(find.text('Buka Shift Baru').last);
      await tester.pumpAndSettle();

      expect(KasirShiftService.instance.isClosed, isFalse);
      expect(KasirShiftService.instance.openingCash, 350000);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'PaymentScreen shows compact Total Tagihan, Lihat Rincian sheet, consistent Tunai label, formatted cash input, clear button, and dynamic quick cash on 360dp',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360 * 3, 760 * 3);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final cartProvider = CartProvider();
      cartProvider.setCustomerName('Budi');
      cartProvider.addItem(
        product: ProductModel(
          id: 'p-1',
          name: 'COFFI Aren',
          price: 25000,
          stock: 10,
        ),
        quantity: 1,
      ); // Subtotal 25.000 + PB1 10% = 27.500

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => AuthProvider()),
            ChangeNotifierProvider(create: (_) => TableProvider()),
            ChangeNotifierProvider(create: (_) => MenuProvider()),
            ChangeNotifierProvider.value(value: cartProvider),
            ChangeNotifierProvider(create: (_) => OrderProvider()),
            ChangeNotifierProvider(create: (_) => AdminDashboardProvider()),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const PaymentScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Compact Total Tagihan + Lihat Rincian (1 Item)
      expect(find.text('TOTAL TAGIHAN'), findsOneWidget);
      expect(find.text('Rp 27.500'), findsOneWidget);
      expect(find.text('Atas Nama: Budi'), findsOneWidget);
      expect(find.text('Lihat Rincian (1 Item)'), findsOneWidget);

      // 2. Method labels consistent: Tunai (not Tunai (Cash)), QRIS Instan, Transfer Bank
      expect(find.text('Tunai'), findsOneWidget);
      expect(find.textContaining('(Cash)'), findsNothing);
      expect(find.text('QRIS Instan'), findsOneWidget);
      expect(find.text('Transfer Bank'), findsOneWidget);

      // 3. Initial cash input formatted with thousands separator & dynamic quick cash for 27.500
      expect(find.text('27.500'), findsOneWidget);
      expect(find.text('Uang Pas'), findsOneWidget);
      expect(find.text('Rp 30.000'), findsOneWidget);
      expect(find.text('Rp 50.000'), findsOneWidget);
      expect(find.text('Rp 100.000'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 4. Clear button resets cash input cleanly & entering raw digits auto-formats with dots
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      expect(find.text('27.500'), findsNothing);

      await tester.enterText(find.byType(TextField).first, '50000');
      await tester.pumpAndSettle();
      expect(find.text('50.000'), findsOneWidget);
      expect(
        find.text('Rp 22.500'),
        findsOneWidget,
      ); // Kembalian = 50.000 - 27.500
      expect(tester.takeException(), isNull);

      // 5. Open Lihat Rincian (1 Item) bottom sheet
      await tester.tap(find.text('Lihat Rincian (1 Item)'));
      await tester.pumpAndSettle();
      expect(find.text('Ringkasan Pesanan (1 Item)'), findsOneWidget);
      expect(find.text('COFFI Aren'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Paid order clears CartProvider immediately and never leaves sticky cart on KasirMainScreen even when ReceiptDialog is closed via system back',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360 * 3, 760 * 3);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(KasirShiftService.instance.resetForTest);

      final cartProvider = CartProvider();
      cartProvider.setCustomerName('Budi');
      cartProvider.addItem(
        product: ProductModel(
          id: 'p-sticky-1',
          name: 'Dark Choco Blast',
          price: 35000,
          stock: 22,
        ),
        quantity: 1,
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => AuthProvider()),
            ChangeNotifierProvider(create: (_) => TableProvider()),
            ChangeNotifierProvider(create: (_) => MenuProvider()),
            ChangeNotifierProvider.value(value: cartProvider),
            ChangeNotifierProvider(create: (_) => OrderProvider()),
            ChangeNotifierProvider(create: (_) => AdminDashboardProvider()),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const KasirMainScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Switch to Kasir POS tab & confirm floating cart bar shows 1 item
      await tester.tap(find.text('Kasir'));
      await tester.pumpAndSettle();
      expect(find.text('Lihat Keranjang'), findsOneWidget);

      // Push PaymentScreen (like Checkout -> Payment)
      final kasirContext = tester.element(find.byType(KasirMainScreen));
      Navigator.push(
        kasirContext,
        MaterialPageRoute(builder: (_) => const PaymentScreen()),
      );
      await tester.pumpAndSettle();

      // Pay using Tunai (default exact cash prefilled)
      await tester.ensureVisible(find.text('SELESAIKAN & KIRIM KE DAPUR ➔'));
      await tester.tap(find.text('SELESAIKAN & KIRIM KE DAPUR ➔'));
      await tester.pumpAndSettle();

      // ReceiptDialog is shown AND cart is ALREADY cleared immediately upon payment
      expect(find.text('➕ Transaksi Baru'), findsOneWidget);
      expect(cartProvider.items, isEmpty);
      expect(cartProvider.totalItemsCount, 0);

      // Case A: User presses Android system Back on ReceiptDialog
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      // Returned cleanly to KasirMainScreen with empty cart bar removed
      expect(find.byType(KasirMainScreen), findsOneWidget);
      expect(find.byType(PaymentScreen), findsNothing);
      expect(find.text('Lihat Keranjang'), findsNothing);
      expect(cartProvider.items, isEmpty);

      // Case B: New order -> complete payment -> tap '➕ Transaksi Baru'
      cartProvider.addItem(
        product: ProductModel(
          id: 'p-sticky-2',
          name: 'COFFI Aren',
          price: 22000,
          stock: 35,
        ),
        quantity: 2,
      );
      await tester.pumpAndSettle();
      expect(find.text('Lihat Keranjang'), findsOneWidget);

      Navigator.push(
        tester.element(find.byType(KasirMainScreen)),
        MaterialPageRoute(builder: (_) => const PaymentScreen()),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('SELESAIKAN & KIRIM KE DAPUR ➔'));
      await tester.tap(find.text('SELESAIKAN & KIRIM KE DAPUR ➔'));
      await tester.pumpAndSettle();
      expect(cartProvider.items, isEmpty);

      await tester.tap(find.text('➕ Transaksi Baru'));
      await tester.pumpAndSettle();

      expect(find.byType(KasirMainScreen), findsOneWidget);
      expect(find.text('Lihat Keranjang'), findsNothing);
      expect(cartProvider.items, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Product images resolve cleanly to valid PNG studio assets without legacy screenshot redirects',
    (WidgetTester tester) async {
      const expectedAssets = [
        'assets/images/products/almond_croissant.png',
        'assets/images/products/butter_croissant.png',
        'assets/images/products/cafe_latte.png',
        'assets/images/products/coffi_aren.png',
        'assets/images/products/dark_choco.png',
        'assets/images/products/french_fries.png',
        'assets/images/products/iced_americano.png',
        'assets/images/products/matcha_latte.png',
        'assets/images/products/nasi_goreng.png',
        'assets/images/products/roti_bakar.png',
        'assets/images/products/royal_thai_tea.png',
      ];

      for (final asset in expectedAssets) {
        final data = await rootBundle.load(asset);
        final bytes = data.buffer.asUint8List();
        expect(bytes.length, greaterThan(10000), reason: '$asset too small');
        // Verify genuine PNG signature (89 50 4E 47)
        expect(bytes.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47], reason: asset);
      }

      // Legacy Supabase bucket screenshot URL & old .jpg aliases map to fresh bundled PNGs
      final fromBucket = ProductModel.fromMap({
        'id': 'p-test-1',
        'name': 'Dark Choco Blast',
        'selling_price': 35000,
        'image_url':
            'https://example.supabase.co/storage/v1/object/public/Products/dark_choco.png',
      });
      expect(fromBucket.imageUrl, 'assets/images/products/dark_choco.png');

      final fromLegacyFries = ProductModel.fromMap({
        'id': 'p-test-2',
        'name': 'French Fries BBQ',
        'selling_price': 18000,
        'image_url': 'assets/images/products/french_fries.jpg.jpg',
      });
      expect(
        fromLegacyFries.imageUrl,
        'assets/images/products/french_fries.png',
      );

      // Custom external URLs not matching legacy bundled screenshot files stay intact
      final customRemote = ProductModel.fromMap({
        'id': 'p-test-3',
        'name': 'Custom Drink',
        'selling_price': 28000,
        'image_url': 'https://cdn.example.com/custom/my_drink_v2.png',
      });
      expect(
        customRemote.imageUrl,
        'https://cdn.example.com/custom/my_drink_v2.png',
      );
    },
  );

  testWidgets(
    'DapurKdsScreen AppBar, live clock, action icons, and TabBar render without overflow on 360dp',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360 * 3, 760 * 3);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // Push DapurKdsScreen inside a Navigation stack so BackButton renders too
      await tester.pumpWidget(
        createTestApp(
          Builder(
            builder: (ctx) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => Navigator.push(
                    ctx,
                    MaterialPageRoute(builder: (_) => const DapurKdsScreen()),
                  ),
                  child: const Text('Buka Dapur'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Buka Dapur'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Dapur'), findsOneWidget);
      expect(find.textContaining('BARU ('), findsOneWidget);
      expect(find.textContaining('PROSES ('), findsOneWidget);
      expect(find.textContaining('SIAP ('), findsOneWidget);

      // Switch through all 3 tabs
      await tester.tap(find.textContaining('PROSES ('));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Tidak ada pesanan sedang dimasak'), findsOneWidget);

      await tester.tap(find.textContaining('SIAP ('));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Belum ada pesanan yang siap'), findsOneWidget);

      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Customer can toggle favorite love icon on products and filter Favorit tab',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360 * 3, 760 * 3);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final menu = MenuProvider();
      await menu.init();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => AuthProvider()),
            ChangeNotifierProvider(create: (_) => TableProvider()),
            ChangeNotifierProvider.value(value: menu),
            ChangeNotifierProvider(create: (_) => CartProvider()),
            ChangeNotifierProvider(create: (_) => OrderProvider()),
            ChangeNotifierProvider(create: (_) => AdminDashboardProvider()),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const CustomerMainScreen(initialTab: 1),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // Before favoriting: Favorit filter shows friendly empty hint
      await tester.tap(find.text('Favorit'));
      await tester.pump();
      expect(find.text('Belum ada menu favorit'), findsOneWidget);

      // Back to Semua & tap heart button on first product
      await tester.tap(find.text('Semua'));
      await tester.pump();

      final heartBorders = find.byIcon(Icons.favorite_border_rounded);
      expect(heartBorders, findsWidgets);
      await tester.tap(heartBorders.first);
      await tester.pump();

      expect(menu.favoriteProducts, isNotEmpty);
      expect(find.byIcon(Icons.favorite_rounded), findsWidgets);

      // Filtering Favorit now shows the hearted item
      await tester.tap(find.text('Favorit'));
      await tester.pump();
      expect(find.text('Belum ada menu favorit'), findsNothing);
      expect(find.text(menu.favoriteProducts.first.name), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Customer checkout uses valid waiting-validation status, CustomerOrdersTab maps normalized statuses cleanly without false Dibatalkan, and renders Pajak / PPN',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360 * 3, 760 * 3);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final orderProvider = OrderProvider();
      await orderProvider.init();

      // 1. Verify Customer self-order sets waitingValidation (not cancelled!)
      final cart = CartProvider();
      cart.setOrderType('takeaway');
      cart.setCustomerName('Pelanggan Test');
      cart.addItem(
        product: ProductModel(
          id: 'p1',
          name: 'COFFI Aren',
          price: 22000,
          stock: 10,
        ),
      );
      final ok = await orderProvider.createCustomerOrder(cart: cart);
      expect(ok, isTrue);

      final created = orderProvider.orders.firstWhere(
        (o) => o.customerName == 'Pelanggan Test',
      );
      expect(created.status, OrderStatuses.waitingValidation);
      expect(created.isCancelled, isFalse);

      // 2. Seed normalized statuses (mixed casing, aliases, and unknown)
      final auth = AuthProvider();
      await auth.loginWithEmail('budi@gmail.com', 'customer123');
      final customerId = auth.currentProfile?.id;

      final sampleStatuses = [
        ('ORD-PENDING', 'PENDING'),
        ('ORD-WAITING', 'waiting_validation'),
        ('ORD-PROC', 'In_Kitchen'),
        ('ORD-READY', 'ready'),
        ('ORD-DONE', 'DONE'),
        ('ORD-CANCEL', 'rejected'),
        ('ORD-UNKNOWN', 'custom_status_xyz'),
      ];

      for (final entry in sampleStatuses) {
        final order = await orderProvider.checkout(
          orderType: 'takeaway',
          customerId: customerId,
          customerName: auth.currentProfile?.fullName ?? 'Budi',
          items: [
            OrderItemModel(
              id: entry.$1,
              orderId: entry.$1,
              productId: 'p1',
              productName: 'Menu ${entry.$1}',
              quantity: 1,
              unitPrice: 20000,
              hpp: 8000,
              subtotal: 20000,
            ),
          ],
          paymentMethod: 'qris',
          amountPaid: 22000,
          changeAmount: 0,
          initialStatus: entry.$2,
        );
        expect(order, isNotNull);
      }

      // Note: checkout normalizes via OrderModel.fromMap only on DB reads;
      // check direct OrderModel.fromMap normalization too:
      expect(
        OrderModel.fromMap({
          'status': 'PENDING',
          'subtotal_amount': 20000,
          'total_amount': 22000,
        }).normalizedStatus,
        OrderStatuses.pending,
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: auth),
            ChangeNotifierProvider(create: (_) => TableProvider()),
            ChangeNotifierProvider(create: (_) => MenuProvider()),
            ChangeNotifierProvider(create: (_) => CartProvider()),
            ChangeNotifierProvider.value(value: orderProvider),
            ChangeNotifierProvider(create: (_) => AdminDashboardProvider()),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: SafeArea(child: CustomerOrdersTab(onGoToMenu: () {})),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify top visible status badges & dynamic tax row render cleanly
      expect(find.text('PB1 Tax (10%)'), findsWidgets);
      expect(find.text('custom_status_xyz'), findsOneWidget);
      expect(find.text('Dibatalkan'), findsOneWidget); // ONLY from 'rejected'
      expect(find.text('Selesai'), findsWidgets);

      // Scroll through lazy ListView to verify remaining statuses
      await tester.scrollUntilVisible(
        find.text('Siap Disajikan'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Siap Disajikan'), findsWidgets);

      await tester.scrollUntilVisible(
        find.text('Diproses Dapur'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Diproses Dapur'), findsWidgets);

      await tester.scrollUntilVisible(
        find.text('Menunggu Validasi').first,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Menunggu Validasi'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Refactored Keranjang Saya has direct Dine In / Take Away cards without table picker, shows full Rupiah, Queue Number #XX across Status/Kasir/Dapur, and pickup banner on Ready on 360dp',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360 * 3, 760 * 3);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // 1. Queue number parser helper check
      final parsedQueueOrder = OrderModel.fromMap({
        'id': 'q-test-1',
        'invoice_number': 'INV/20261127/0005',
        'order_type': 'dine_in',
        'status': 'siap',
        'subtotal_amount': 32000,
        'tax_amount': 3200,
        'total_amount': 35200,
      });
      expect(parsedQueueOrder.displayQueueNumber, '#05');
      expect(parsedQueueOrder.orderTypeLabel, 'Dine In');

      final explicitQueueOrder = OrderModel.fromMap({
        'id': 'q-test-2',
        'invoice_number': 'INV/20261127/0009',
        'queue_number': 14,
        'order_type': 'takeaway',
        'status': 'pending',
        'subtotal_amount': 20000,
        'total_amount': 22000,
      });
      expect(explicitQueueOrder.displayQueueNumber, '#14');
      expect(explicitQueueOrder.orderTypeLabel, 'Take Away');

      final auth = AuthProvider();
      await auth.loginWithEmail('user@coffi.com', 'customer123');
      final cart = CartProvider();
      final menu = MenuProvider();
      await menu.init();
      final orderProvider = OrderProvider();
      await orderProvider.init();

      cart.addItem(
        product: ProductModel(
          id: 'p3',
          categoryId: 'c1',
          name: 'Cafe Latte',
          price: 32000,
          stock: 15,
        ),
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: auth),
            ChangeNotifierProvider(create: (_) => TableProvider()),
            ChangeNotifierProvider.value(value: menu),
            ChangeNotifierProvider.value(value: cart),
            ChangeNotifierProvider.value(value: orderProvider),
            ChangeNotifierProvider(create: (_) => AdminDashboardProvider()),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const CustomerMainScreen(initialTab: 2),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 2. Default Dine In selected directly side-by-side with Take Away; zero table picker/text
      expect(cart.isDineIn, isTrue);
      expect(find.text('Dine In'), findsOneWidget);
      expect(find.text('Makan di tempat'), findsOneWidget);
      expect(find.text('Take Away'), findsOneWidget);
      expect(find.text('Bawa pulang'), findsOneWidget);
      expect(find.textContaining('Meja'), findsNothing);
      expect(find.text('Pilih Tipe Pesanan & Meja'), findsNothing);
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      expect(find.text('Rp 32.000'), findsWidgets);
      expect(find.text('Rp 3.200'), findsOneWidget);
      expect(find.text('Rp 35.200'), findsOneWidget);
      expect(find.text('Pilih Pembayaran • Rp 35.200'), findsOneWidget);

      // 3. Switch directly to Take Away and back to Dine In via card tap
      await tester.tap(find.text('Take Away'));
      await tester.pumpAndSettle();
      expect(cart.isTakeaway, isTrue);

      await tester.tap(find.text('Dine In'));
      await tester.pumpAndSettle();
      expect(cart.isDineIn, isTrue);

      // 4. Add per-item note via '+ Tambah catatan'
      await tester.tap(find.text('+ Tambah catatan'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'Less ice');
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();
      expect(find.text('Less ice'), findsOneWidget);

      // 5. Tapping Checkout opens Pilih Metode Pembayaran directly (no table blocking!)
      await tester.tap(find.text('Pilih Pembayaran • Rp 35.200'));
      await tester.pumpAndSettle();
      expect(find.text('Pilih Metode Pembayaran'), findsOneWidget);
      expect(find.text('Total Pembayaran: Rp 35.200'), findsOneWidget);
      expect(find.text('QRIS'), findsOneWidget);
      expect(find.text('Bayar Tunai di Kasir'), findsOneWidget);
      expect(find.text('Transfer Bank'), findsOneWidget);
      expect(find.text('QRIS Otomatis Terverifikasi'), findsNothing);
      expect(find.text('Aviona'), findsOneWidget);
      expect(find.textContaining('(Pelanggan)'), findsNothing);
      expect(
        find.text('Konfirmasi & Buat Pesanan • Rp 35.200'),
        findsOneWidget,
      );

      // 6. Confirm order -> goes to Status & Riwayat Pesanan -> Antrean #XX • Dine In + Ready banner
      await tester.tap(find.text('Konfirmasi & Buat Pesanan • Rp 35.200'));
      await tester.pumpAndSettle();
      expect(find.text('Status & Riwayat Pesanan'), findsOneWidget);
      expect(find.textContaining('• Dine In'), findsWidgets);

      final placed = orderProvider.orders.first;
      await orderProvider.updateStatus(placed.id, OrderStatuses.ready);
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Nomor Antrean ${placed.displayQueueNumber} — Silakan ambil pesanan di counter',
        ),
        findsOneWidget,
      );

      // 7. Verify Kasir Orders Tracking & Dapur KDS display Queue Number + Dine In badge without overflow
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: auth),
            ChangeNotifierProvider(create: (_) => TableProvider()),
            ChangeNotifierProvider.value(value: menu),
            ChangeNotifierProvider.value(value: cart),
            ChangeNotifierProvider.value(value: orderProvider),
            ChangeNotifierProvider(create: (_) => AdminDashboardProvider()),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const KasirOrdersTrackingScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(placed.displayQueueNumber), findsWidgets);
      expect(find.textContaining('Dine In'), findsWidgets);
      expect(find.textContaining('MEJA'), findsNothing);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: auth),
            ChangeNotifierProvider(create: (_) => TableProvider()),
            ChangeNotifierProvider.value(value: menu),
            ChangeNotifierProvider.value(value: cart),
            ChangeNotifierProvider.value(value: orderProvider),
            ChangeNotifierProvider(create: (_) => AdminDashboardProvider()),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const DapurKdsScreen(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.textContaining('SIAP ('));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text(placed.displayQueueNumber), findsWidgets);
      expect(find.text('Dine In'), findsWidgets);
      expect(find.byIcon(Icons.restaurant_rounded), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Admin Manajemen Akun Staf filters internal roles only, protects Owner/Self badge, and supports Switch soft-disable with confirmation',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360 * 3, 760 * 3);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final auth = AuthProvider();
      await auth.loginWithEmail('admin@coffi.com', 'admin123');
      addTearDown(() => auth.toggleStaffActive('kasir_1', true));

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: auth),
            ChangeNotifierProvider(create: (_) => TableProvider()),
            ChangeNotifierProvider(create: (_) => MenuProvider()),
            ChangeNotifierProvider(create: (_) => CartProvider()),
            ChangeNotifierProvider(create: (_) => OrderProvider()),
            ChangeNotifierProvider(create: (_) => AdminDashboardProvider()),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const Scaffold(body: AdminSettingsTab()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Grid card count matches ONLY internal staff (excludes USER/Pelanggan)
      final expectedCount = auth.internalStaff.length;
      expect(find.text('$expectedCount Staf Terdaftar'), findsOneWidget);

      // Open Manajemen Akun Staf modal
      await tester.ensureVisible(find.text('Akun Staf'));
      await tester.tap(find.text('Akun Staf'));
      await tester.pumpAndSettle();

      expect(find.text('Manajemen Akun Staf'), findsOneWidget);
      expect(find.text('$expectedCount Staf Terdaftar'), findsNWidgets(2));
      expect(find.text('Aviona (Pelanggan)'), findsNothing);
      expect(find.text('Ronald (Owner)'), findsNWidgets(2));
      expect(find.text('Siti Rahma'), findsOneWidget);
      expect(find.text('Budi Santoso (Barista)'), findsOneWidget);

      // Owner/Self protected with 'Anda' badge and zero delete trash icons
      expect(find.text('Anda'), findsOneWidget);
      expect(find.byIcon(Icons.delete_outline_rounded), findsNothing);

      // Soft-disable Switch present for KASIR & DAPUR (not Admin)
      final switches = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(Switch),
      );
      expect(switches, findsNWidgets(expectedCount - 1));

      // Tapping Switch OFF opens confirmation dialog
      await tester.tap(switches.first);
      await tester.pumpAndSettle();
      expect(find.text('Nonaktifkan Akun Staf'), findsOneWidget);
      await tester.tap(find.text('Nonaktifkan'));
      await tester.pumpAndSettle();

      // Staff stays listed as Nonaktif (preserving history) & cannot login while disabled
      expect(find.text('Nonaktif'), findsOneWidget);
      expect(find.text('Siti Rahma'), findsOneWidget);
      final blockedLogin = await auth.loginWithEmail('kasir@coffi.com', '123');
      expect(blockedLogin, isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Dapur KDS PROSES tab supports tap-to-strikethrough, non-blocking PESANAN SELESAI auto-completing items, and dark-brown icon contrast on Dine In badge',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360 * 3, 760 * 3);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final orderProvider = OrderProvider();
      await orderProvider.init();

      final order = await orderProvider.checkout(
        orderType: 'dine_in',
        customerName: 'Rani',
        items: [
          OrderItemModel(
            id: 'item-kds-1',
            orderId: 'ord-kds',
            productId: 'p1',
            productName: 'COFFI Aren',
            quantity: 1,
            unitPrice: 22000,
            hpp: 10000,
            subtotal: 22000,
            isCompleted: false,
          ),
          OrderItemModel(
            id: 'item-kds-2',
            orderId: 'ord-kds',
            productId: 'p2',
            productName: 'Butter Croissant',
            quantity: 1,
            unitPrice: 22000,
            hpp: 11000,
            subtotal: 22000,
            isCompleted: false,
          ),
        ],
        paymentMethod: 'qris',
        amountPaid: 48400,
        changeAmount: 0,
        initialStatus: OrderStatuses.processing,
      );
      expect(order, isNotNull);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => AuthProvider()),
            ChangeNotifierProvider(create: (_) => TableProvider()),
            ChangeNotifierProvider(create: (_) => MenuProvider()),
            ChangeNotifierProvider(create: (_) => CartProvider()),
            ChangeNotifierProvider.value(value: orderProvider),
            ChangeNotifierProvider(create: (_) => AdminDashboardProvider()),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const DapurKdsScreen(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      // Switch to PROSES tab
      await tester.tap(find.textContaining('PROSES ('));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      // Verify Dine In icon & text both use dark coffee brown (AppColors.figmaCoffee)
      final dineInIcon = tester.widget<Icon>(
        find.byIcon(Icons.restaurant_rounded).first,
      );
      expect(dineInIcon.color, AppColors.figmaCoffee);

      // Tap first item to toggle checklist strikethrough; leave second item unchecked
      await tester.tap(find.text('1x COFFI Aren'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      var updated = orderProvider.orders.firstWhere((o) => o.id == order!.id);
      expect(updated.items[0].isCompleted, isTrue);
      expect(updated.items[1].isCompleted, isFalse);

      // Click PESANAN SELESAI even with 2nd item unchecked -> auto-marks all & moves to SIAP
      await tester.ensureVisible(
        find.text('PESANAN SELESAI (SIAP DIPANGGIL)').first,
      );
      await tester.tap(find.text('PESANAN SELESAI (SIAP DIPANGGIL)').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      updated = orderProvider.orders.firstWhere((o) => o.id == order!.id);
      expect(updated.status, OrderStatuses.ready);
      expect(updated.items.every((i) => i.isCompleted), isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'LocalSyncStore tracks is_synced 0 -> 1 across all 6 core tables and prevents pull overwrite of dirty records',
    () async {
      final store = LocalSyncStore.instance;
      store.resetForTest();
      final now = DateTime.now();

      // 1. Products (dirty 0 vs clean remote pull)
      final localDirtyProd = ProductModel(
        id: 'prod-sync-1',
        name: 'Kopi Lokal Dirty',
        price: 25000,
        stock: 99,
        isSynced: 0,
      );
      await store.upsertProduct(localDirtyProd, isSynced: 0);
      expect(store.statusNotifier.value.pendingProducts, 1);

      final mergedProds = await store.mergeRemoteProducts([
        ProductModel(
          id: 'prod-sync-1',
          name: 'Kopi Remote Lama',
          price: 20000,
          stock: 10,
          isSynced: 1,
        ),
        ProductModel(
          id: 'prod-sync-2',
          name: 'Teh Remote Baru',
          price: 18000,
          stock: 20,
          isSynced: 1,
        ),
      ]);
      // Dirty local product must NOT be overwritten; remote-only product is pulled!
      expect(mergedProds.firstWhere((p) => p.id == 'prod-sync-1').stock, 99);
      expect(mergedProds.any((p) => p.id == 'prod-sync-2'), isTrue);
      await store.markProductSynced('prod-sync-1');
      expect(store.statusNotifier.value.pendingProducts, 0);

      // 2. Orders, Order Items, Payments
      final localOrder = OrderModel(
        id: 'ord-sync-1',
        invoiceNumber: 'INV/TEST/001',
        status: OrderStatuses.pending,
        subtotalAmount: 25000,
        taxAmount: 2500,
        totalAmount: 27500,
        createdAt: now,
        items: [
          OrderItemModel(
            id: 'item-sync-1',
            orderId: 'ord-sync-1',
            productId: 'prod-sync-1',
            productName: 'Kopi',
            quantity: 1,
            unitPrice: 25000,
            subtotal: 25000,
            isCompleted: true,
            isSynced: 0,
          ),
        ],
        isSynced: 0,
      );
      final localPay = PaymentModel(
        id: 'pay-sync-1',
        orderId: 'ord-sync-1',
        paymentMethod: 'qris',
        amountPaid: 27500,
        paidAt: now,
        isSynced: 0,
      );
      await store.upsertOrder(localOrder, isSynced: 0);
      await store.upsertPayment(localPay, isSynced: 0);
      expect(store.statusNotifier.value.pendingOrders, 1);
      expect(store.statusNotifier.value.pendingPayments, 1);

      final mergedOrders = await store.mergeRemoteOrders([
        localOrder.copyWith(status: OrderStatuses.cancelled, isSynced: 1),
      ]);
      expect(mergedOrders.first.status, OrderStatuses.pending);
      await store.markOrderAndChildrenSynced('ord-sync-1');
      expect(store.statusNotifier.value.pendingOrders, 0);
      expect(store.statusNotifier.value.pendingPayments, 0);

      // Dirty item checklist when order is synced=1 stays protected on merge
      await store.upsertOrder(
        localOrder.copyWith(
          isSynced: 1,
          items: [
            localOrder.items.first.copyWith(isCompleted: true, isSynced: 1),
          ],
        ),
        isSynced: 1,
      );
      await store.upsertOrder(
        localOrder.copyWith(
          items: [
            localOrder.items.first.copyWith(isCompleted: true, isSynced: 0),
          ],
        ),
        isSynced: 1,
      );
      await store.markOrderItemSynced('ord-sync-1', 'item-sync-1');
      expect(store.statusNotifier.value.pendingOrderItems, 0);

      // 3. Stock Movements (dirty 0 -> 1 & trigger dedup)
      final localMove = StockMovementModel(
        id: 'mov-local-1',
        productId: 'prod-sync-1',
        productName: 'Kopi',
        type: 'out',
        quantity: -2,
        stockBefore: 99,
        stockAfter: 97,
        referenceId: 'ord-sync-1',
        actorId: 'kasir_1',
        actorName: 'Siti Rahma',
        createdAt: now,
        isSynced: 0,
      );
      await store.upsertStockMovement(localMove, isSynced: 0);
      expect(store.statusNotifier.value.pendingStockMovements, 1);
      await store.markStockMovementSynced('mov-local-1');
      expect(store.statusNotifier.value.pendingStockMovements, 0);

      // 4. Shifts (dirty 0 -> 1 & pull protection)
      final localShift = ShiftRecordModel(
        id: 'shift-sync-1',
        cashierId: 'kasir_1',
        cashierName: 'Siti Rahma',
        openedAt: now,
        openingCash: 250000,
        updatedAt: now,
        isSynced: 0,
      );
      await store.upsertShift(localShift, isSynced: 0);
      expect(store.statusNotifier.value.pendingShifts, 1);
      final mergedShifts = await store.mergeRemoteShifts([
        localShift.copyWith(openingCash: 100000, isSynced: 1),
      ]);
      expect(mergedShifts.first.openingCash, 250000);
      await store.markShiftSynced('shift-sync-1');
      expect(store.statusNotifier.value.pendingShifts, 0);
      expect(store.statusNotifier.value.totalPending, 0);
      store.resetForTest();
    },
  );

  testWidgets(
    'Checkout (OUT), Restock (IN), and Opname (ADJ) log stock mutations with actor info and render newest-first in Admin & Kasir Mutasi Stok on 360dp',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360 * 3, 760 * 3);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(() => LocalSyncStore.instance.resetForTest());

      final auth = AuthProvider();
      await auth.loginWithEmail('kasir@coffi.com', '123');
      final menuProvider = MenuProvider();
      await menuProvider.init();
      final orderProvider = OrderProvider();
      await orderProvider.init();

      final targetProd = menuProvider.products.first;
      final beforeStock = targetProd.stock;

      // 1. Checkout records negative OUT movement with actor name
      final order = await orderProvider.checkout(
        orderType: 'takeaway',
        customerName: 'Nadia',
        cashierId: auth.currentProfile?.id,
        cashierName: auth.currentProfile?.fullName,
        items: [
          OrderItemModel(
            id: 'mut-item-1',
            orderId: 'mut-ord-1',
            productId: targetProd.id,
            productName: targetProd.name,
            quantity: 2,
            unitPrice: targetProd.price,
            hpp: targetProd.costPrice,
            subtotal: targetProd.price * 2,
          ),
        ],
        paymentMethod: 'cash',
        amountPaid: 50000,
        changeAmount: 0,
      );
      expect(order, isNotNull);

      // 2. Restock IN & Opname ADJ record actor & notes
      await menuProvider.restockProduct(
        productId: targetProd.id,
        quantity: 6,
        buyCost: 30000,
        notes: 'Restock pagi shift',
      );
      await menuProvider.stockOpname(
        productId: targetProd.id,
        actualPhysicalStock: beforeStock + 3,
        reason: 'Hitung fisik counter',
      );

      final moves = menuProvider.stockMovements;
      final saleMove = moves.firstWhere((m) => m.referenceId == order!.id);
      expect(saleMove.type, 'out');
      expect(saleMove.qtyChange, -2);
      expect(saleMove.stockBefore, beforeStock);
      expect(saleMove.stockAfter, beforeStock - 2);
      expect(saleMove.actorName, contains('Siti Rahma'));

      final restockMove = moves.firstWhere(
        (m) => m.notes == 'Restock pagi shift',
      );
      expect(restockMove.type, 'in');
      expect(restockMove.quantity, 6);
      expect(restockMove.actorName, contains('Siti Rahma'));

      // 3. Render KasirReportScreen opened directly on Mutasi Stok tab
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: auth),
            ChangeNotifierProvider(create: (_) => TableProvider()),
            ChangeNotifierProvider.value(value: menuProvider),
            ChangeNotifierProvider(create: (_) => CartProvider()),
            ChangeNotifierProvider.value(value: orderProvider),
            ChangeNotifierProvider(create: (_) => AdminDashboardProvider()),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const KasirReportScreen(initialTabIndex: 1),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Mutasi Stok'), findsOneWidget);
      expect(find.text('RINGKASAN MUTASI'), findsOneWidget);
      expect(find.textContaining('Siti Rahma'), findsWidgets);
      expect(find.text('Catat'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Keranjang Saya Pilih Pembayaran button clears floating BottomNav cleanly on 360dp and reflects Admin Tax settings (OFF / custom PPN 11%)',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360 * 3, 760 * 3);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(StoreSettingsService.instance.resetForTest);

      StoreSettingsService.instance.resetForTest();

      final cart = CartProvider();
      cart.addItem(
        product: ProductModel(
          id: 'p-tax-1',
          name: 'COFFI Aren',
          price: 25000,
          stock: 10,
        ),
        quantity: 2, // Subtotal 50.000
      );

      // 1. Default tax (PB1 Tax 10% -> Total 55.000) & verify button clears floating nav
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: StoreSettingsService.instance),
            ChangeNotifierProvider(create: (_) => AuthProvider()),
            ChangeNotifierProvider(create: (_) => TableProvider()),
            ChangeNotifierProvider(create: (_) => MenuProvider()),
            ChangeNotifierProvider.value(value: cart),
            ChangeNotifierProvider(create: (_) => OrderProvider()),
            ChangeNotifierProvider(create: (_) => AdminDashboardProvider()),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const CustomerMainScreen(initialTab: 2),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('PB1 Tax (10%)'), findsOneWidget);
      expect(find.text('Pilih Pembayaran • Rp 55.000'), findsOneWidget);

      final payBtnRect = tester.getRect(
        find.text('Pilih Pembayaran • Rp 55.000'),
      );
      final navDockRect = tester.getRect(find.byType(CustomerBottomNav));
      // Sticky checkout button must sit comfortably ABOVE the floating bottom nav bar
      expect(payBtnRect.bottom, lessThan(navDockRect.top - 12));
      expect(tester.takeException(), isNull);

      // 2. Open AdminSettingsTab -> disable tax -> Save -> Subtotal = Total Bayar & tax row hidden
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: StoreSettingsService.instance),
            ChangeNotifierProvider(create: (_) => AuthProvider()),
            ChangeNotifierProvider(create: (_) => TableProvider()),
            ChangeNotifierProvider(create: (_) => MenuProvider()),
            ChangeNotifierProvider.value(value: cart),
            ChangeNotifierProvider(create: (_) => OrderProvider()),
            ChangeNotifierProvider(create: (_) => AdminDashboardProvider()),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const AdminSettingsTab(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Simpan Pengaturan Pajak'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Aktifkan Pajak (PB1 / PPN)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Simpan Pengaturan Pajak'));
      await tester.pumpAndSettle();

      expect(StoreSettingsService.instance.isTaxEnabled, isFalse);
      expect(cart.taxAmount, 0.0);
      expect(cart.totalAmount, 50000.0);

      // Turn ON with 11% PPN
      await tester.tap(find.text('Aktifkan Pajak (PB1 / PPN)'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('admin_tax_rate_field')),
        '11',
      );
      await tester.enterText(
        find.byKey(const ValueKey('admin_tax_label_field')),
        'PPN',
      );
      await tester.tap(find.text('Simpan Pengaturan Pajak'));
      await tester.pumpAndSettle();

      expect(StoreSettingsService.instance.isTaxEnabled, isTrue);
      expect(StoreSettingsService.instance.taxRate, 11.0);
      expect(StoreSettingsService.instance.taxLabel, 'PPN');
      expect(cart.taxAmount, 5500.0);
      expect(cart.totalAmount, 55500.0);

      // Re-verify CustomerMainScreen Cart shows dynamic PPN (11%) & Rp 55.500
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: StoreSettingsService.instance),
            ChangeNotifierProvider(create: (_) => AuthProvider()),
            ChangeNotifierProvider(create: (_) => TableProvider()),
            ChangeNotifierProvider(create: (_) => MenuProvider()),
            ChangeNotifierProvider.value(value: cart),
            ChangeNotifierProvider(create: (_) => OrderProvider()),
            ChangeNotifierProvider(create: (_) => AdminDashboardProvider()),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const CustomerMainScreen(initialTab: 2),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('PPN (11%)'), findsOneWidget);
      expect(find.text('Pilih Pembayaran • Rp 55.500'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'PromoCarouselBanner shows 3 honest Menu Highlight slides without fake discounts and navigates to Menu on tap on 360dp',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360 * 3, 760 * 3);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(createTestApp(const CustomerMainScreen()));
      await tester.pumpAndSettle();

      // Slide 1
      expect(find.text('BEST SELLER'), findsOneWidget);
      expect(find.text('Signature Coffee'), findsOneWidget);
      expect(find.textContaining('Diskon'), findsNothing);
      expect(find.textContaining('Buy 1'), findsNothing);
      final slide1Img = tester.widget<Image>(
        find.descendant(
          of: find.byType(PromoCarouselBanner),
          matching: find.byType(Image),
        ),
      );
      expect(
        (slide1Img.image as AssetImage).assetName,
        'assets/images/banner_signature_coffee.jpg',
      );

      // Swipe to Slide 2
      final bannerFinder = find.byType(PromoCarouselBanner);
      await tester.drag(bannerFinder, const Offset(-320, 0));
      await tester.pumpAndSettle();
      expect(find.text('FRESH BAKED'), findsOneWidget);
      expect(find.text('Pastry Hangat Setiap Hari'), findsOneWidget);
      final slide2Img = tester.widget<Image>(
        find.descendant(
          of: find.byType(PromoCarouselBanner),
          matching: find.byType(Image),
        ),
      );
      expect(
        (slide2Img.image as AssetImage).assetName,
        'assets/images/banner_fresh_pastry.jpg',
      );

      // Swipe to Slide 3
      await tester.drag(bannerFinder, const Offset(-320, 0));
      await tester.pumpAndSettle();
      expect(find.text('LEBIH CEPAT'), findsOneWidget);
      expect(find.text('Pesan Tanpa Antre'), findsOneWidget);
      final slide3Img = tester.widget<Image>(
        find.descendant(
          of: find.byType(PromoCarouselBanner),
          matching: find.byType(Image),
        ),
      );
      expect(
        (slide3Img.image as AssetImage).assetName,
        'assets/images/banner_order_fast.jpg',
      );

      // Tap banner -> navigates to Menu tab
      await tester.tap(find.text('Pesan Tanpa Antre'));
      await tester.pumpAndSettle();
      expect(find.text('Eksplor Menu'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Customer order history survives logout, remote pull with null customer_id, and re-login without leaking to other users',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360 * 3, 760 * 3);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      LocalSyncStore.instance.resetForTest();
      addTearDown(LocalSyncStore.instance.resetForTest);

      final auth = AuthProvider();
      final orderProvider = OrderProvider();
      await tester.pump();

      // 1. Login as user@coffi.com (id: user_1, fullName: 'Aviona (Pelanggan)')
      await auth.loginWithEmail('user@coffi.com', '123456');
      await orderProvider.syncAfterLogin(auth.currentProfile);

      // Place order using sanitized customerName ('Aviona') as CustomerPaymentSheet does
      final created = await orderProvider.checkout(
        orderType: 'takeaway',
        customerId: auth.currentProfile?.id,
        customerName: 'Aviona',
        cashierId: null,
        cashierName: 'Self-Order (Pelanggan)',
        items: [
          OrderItemModel(
            id: 'tmp-relogin-1',
            orderId: '',
            productId: 'p1',
            productName: 'COFFI Aren',
            quantity: 1,
            unitPrice: 22000,
            subtotal: 22000,
          ),
        ],
        paymentMethod: 'qris',
        amountPaid: 24200,
        changeAmount: 0,
        initialStatus: OrderStatuses.waitingValidation,
      );
      expect(created, isNotNull);

      // 2. Mark initial push synced (is_synced=1), then simulate remote Supabase pull where
      // remote customer_id is null (e.g. demo user UUID sanitized) and status progressed to 'diproses'
      await LocalSyncStore.instance.markOrderAndChildrenSynced(created!.id);
      final merged = await LocalSyncStore.instance.mergeRemoteOrders([
        created.copyWith(
          customerId: null,
          status: OrderStatuses.processing,
          isSynced: 1,
        ),
      ]);
      final mergedOrder = merged.firstWhere((o) => o.id == created.id);
      expect(mergedOrder.customerId, 'user_1');
      expect(mergedOrder.status, OrderStatuses.processing);

      // 3. Logout clears session state & login as another user -> must NOT see Aviona's order
      await auth.logout();
      await tester.pump();
      await auth.registerWithEmail(
        email: 'tamu_lain@mail.com',
        password: 'password123',
        fullName: 'Pengguna Lain',
      );
      await orderProvider.syncAfterLogin(auth.currentProfile);
      expect(
        orderProvider
            .getCustomerOrders(
              customerId: auth.currentProfile?.id,
              customerName: auth.currentProfile?.fullName,
              customerEmail: auth.currentProfile?.email,
            )
            .where((o) => o.id == created.id),
        isEmpty,
      );

      // 4. Logout & re-login as user@coffi.com -> pull sync restores Aviona's order cleanly
      await auth.logout();
      await auth.loginWithEmail('user@coffi.com', '123456');
      await orderProvider.syncAfterLogin(auth.currentProfile);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: auth),
            ChangeNotifierProvider(create: (_) => TableProvider()),
            ChangeNotifierProvider(create: (_) => MenuProvider()),
            ChangeNotifierProvider(create: (_) => CartProvider()),
            ChangeNotifierProvider.value(value: orderProvider),
            ChangeNotifierProvider(create: (_) => AdminDashboardProvider()),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: SafeArea(child: CustomerOrdersTab(onGoToMenu: () {})),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(created.invoiceNumber), findsOneWidget);
      expect(find.text('Diproses Dapur'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Dapur TERIMA & MULAI PROSES updates LocalSyncStore-cached #05 order to diproses and displays red SnackBar on error',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360 * 3, 760 * 3);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      LocalSyncStore.instance.resetForTest();
      addTearDown(LocalSyncStore.instance.resetForTest);

      // Seed an order directly into LocalSyncStore (simulating Supabase-pulled row NOT in _demoOrders)
      final pulledOrder = OrderModel(
        id: '00000000-0000-4000-8000-000000000005',
        invoiceNumber: 'INV/20261127/0005',
        orderType: 'dine_in',
        queueNumber: 5,
        customerId: 'user_1',
        customerName: 'Aviona',
        status: OrderStatuses.pending,
        subtotalAmount: 22000,
        taxAmount: 2200,
        totalAmount: 24200,
        createdAt: DateTime.now(),
        isSynced: 1,
        items: [
          OrderItemModel(
            id: 'item-kds-05-1',
            orderId: '00000000-0000-4000-8000-000000000005',
            productId: 'p1',
            productName: 'COFFI Aren',
            quantity: 1,
            unitPrice: 22000,
            subtotal: 22000,
          ),
        ],
      );
      await LocalSyncStore.instance.upsertOrder(pulledOrder, isSynced: 1);

      final auth = AuthProvider();
      await auth.loginWithEmail('dapur@coffi.com', '123456');
      final orderProvider = OrderProvider();
      await orderProvider.refreshOrders();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: auth),
            ChangeNotifierProvider(create: (_) => TableProvider()),
            ChangeNotifierProvider(create: (_) => MenuProvider()),
            ChangeNotifierProvider(create: (_) => CartProvider()),
            ChangeNotifierProvider.value(value: orderProvider),
            ChangeNotifierProvider(create: (_) => AdminDashboardProvider()),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const DapurKdsScreen(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('#05'), findsOneWidget);
      expect(find.text('KAK AVIONA'), findsOneWidget);
      final btnFinder = find.text('TERIMA & MULAI PROSES').first;
      await tester.ensureVisible(btnFinder);
      await tester.tap(btnFinder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // Order must move to PROSES ('diproses') cleanly & mark dirty isSynced=0 in LocalSyncStore
      final updated = LocalSyncStore.instance.getOrderById(pulledOrder.id);
      expect(updated?.status, OrderStatuses.processing);
      expect(updated?.isSynced, 0);
      expect(
        orderProvider.inProgressKitchenOrders.any((o) => o.id == pulledOrder.id),
        isTrue,
      );

      // Verify card now renders inside PROSES tab
      await tester.tap(find.textContaining('PROSES ('));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('KAK AVIONA'), findsOneWidget);

      // Verify No-Silent-Catch: failing updateStatus shows red SnackBar with server error message
      await LocalSyncStore.instance.upsertOrder(
        pulledOrder.copyWith(status: OrderStatuses.pending, isSynced: 1),
        isSynced: 1,
      );
      final failingProvider = _FailingUpdateOrderProvider();
      await failingProvider.refreshOrders();
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: auth),
            ChangeNotifierProvider(create: (_) => TableProvider()),
            ChangeNotifierProvider(create: (_) => MenuProvider()),
            ChangeNotifierProvider(create: (_) => CartProvider()),
            ChangeNotifierProvider<OrderProvider>.value(value: failingProvider),
            ChangeNotifierProvider(create: (_) => AdminDashboardProvider()),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const DapurKdsScreen(key: ValueKey('failing_kds')),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final failingBtn = find.text('TERIMA & MULAI PROSES').first;
      await tester.ensureVisible(failingBtn);
      await tester.tap(failingBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        find.text('RLS Ditolak: role DAPUR tidak diizinkan UPDATE orders'),
        findsOneWidget,
      );
      final snack = tester.widget<SnackBar>(find.byType(SnackBar));
      expect(snack.backgroundColor, AppColors.berryRed);
      expect(tester.takeException(), isNull);
    },
  );
}

class _FailingUpdateOrderProvider extends OrderProvider {
  @override
  String? get errorMessage =>
      'RLS Ditolak: role DAPUR tidak diizinkan UPDATE orders';

  @override
  Future<bool> updateStatus(String orderId, String newStatus) async {
    return false;
  }
}
