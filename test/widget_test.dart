import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:coffi/core/theme/app_theme.dart';
import 'package:coffi/main.dart';
import 'package:coffi/providers/admin_dashboard_provider.dart';
import 'package:coffi/providers/auth_provider.dart';
import 'package:coffi/providers/cart_provider.dart';
import 'package:coffi/providers/menu_provider.dart';
import 'package:coffi/providers/order_provider.dart';
import 'package:coffi/providers/table_provider.dart';
import 'package:coffi/services/supabase_service.dart';
import 'package:coffi/views/admin/admin_main_screen.dart';
import 'package:coffi/views/auth/login_screen.dart';
import 'package:coffi/views/auth/register_screen.dart';
import 'package:coffi/views/auth/welcome_screen.dart';
import 'package:coffi/views/customer/customer_main_screen.dart';
import 'package:coffi/views/kasir/kasir_barcode_scanner_screen.dart';
import 'package:coffi/views/kasir/kasir_main_screen.dart';
import 'package:coffi/views/kasir/kasir_orders_tracking_screen.dart';
import 'package:coffi/views/kasir/kasir_report_screen.dart';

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

    // Banner copy is rendered once (no duplicated text baked into the image).
    expect(find.text('Buy 1 Get 1 Free!'), findsOneWidget);
    expect(find.text('LIMITED TIME'), findsOneWidget);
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
    expect(find.text('COFFI (Senopati)'), findsOneWidget);
    expect(find.text('Rekomendasi Favorit'), findsOneWidget);
    expect(find.text('LIHAT SEMUA'), findsOneWidget);
    expect(find.text('LIMITED TIME'), findsOneWidget);
    expect(find.text('Buy 1 Get 1 Free!'), findsOneWidget);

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
  });

  testWidgets('KasirMainScreen images & Antrean status updates do not get stuck on revisit', (WidgetTester tester) async {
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
  });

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

      // 5. Tap Laporan -> dedicated KasirReportScreen
      await tester.tap(find.text('Laporan'));
      await tester.pumpAndSettle();
      expect(find.byType(KasirReportScreen), findsOneWidget);
      expect(find.text('Laporan Kasir'), findsOneWidget);
      expect(find.text('Ringkasan Shift'), findsOneWidget);
      expect(find.text('TOTAL PENJUALAN HARI INI'), findsOneWidget);
      expect(find.text('Rincian Metode Pembayaran'), findsOneWidget);
      expect(find.text('Rekap Laci Kas (Shift Kasir)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
