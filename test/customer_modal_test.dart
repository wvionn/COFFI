import 'package:coffi/core/theme/app_theme.dart';
import 'package:coffi/models/product_model.dart';
import 'package:coffi/providers/auth_provider.dart';
import 'package:coffi/providers/cart_provider.dart';
import 'package:coffi/providers/menu_provider.dart';
import 'package:coffi/services/supabase_service.dart';
import 'package:coffi/views/customer/tabs/customer_dashboard_tab.dart';
import 'package:coffi/views/customer/tabs/customer_menu_tab.dart';
import 'package:coffi/views/customer/widgets/customer_favorite_card.dart';
import 'package:coffi/views/customer/widgets/customer_product_card.dart';
import 'package:coffi/views/customer/widgets/customer_product_customization_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

Widget _wrapWithProviders(
  Widget child, {
  AuthProvider? auth,
  MenuProvider? menu,
  CartProvider? cart,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider.value(value: auth ?? AuthProvider()),
      ChangeNotifierProvider.value(value: menu ?? MenuProvider()),
      ChangeNotifierProvider.value(value: cart ?? CartProvider()),
    ],
    child: MaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(body: child),
    ),
  );
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await SupabaseService.instance.initialize();
  });

  testWidgets(
    'Dashboard FavoriteCard + button opens modal and lets user set quantity before adding to cart',
    (tester) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final cart = CartProvider();
      final menu = MenuProvider();
      await menu.init();

      await tester.pumpWidget(
        _wrapWithProviders(
          CustomerDashboardTab(onNavigateToMenu: () {}, onOpenProfile: () {}),
          cart: cart,
          menu: menu,
        ),
      );
      await tester.pumpAndSettle();

      await tester.drag(
        find.text('Mau ngopi apa hari ini?'),
        const Offset(0, -280),
      );
      await tester.pumpAndSettle();

      final favPlus = find.descendant(
        of: find.byType(CustomerFavoriteCard).first,
        matching: find.byIcon(Icons.add_rounded),
      );
      expect(favPlus, findsOneWidget);

      await tester.tap(favPlus);
      await tester.pumpAndSettle();

      expect(find.byType(CustomerProductCustomizationSheet), findsOneWidget);
      expect(cart.totalItemsCount, 0);

      final modalPlus = find.descendant(
        of: find.byType(CustomerProductCustomizationSheet),
        matching: find.byIcon(Icons.add_rounded),
      );
      await tester.tap(modalPlus);
      await tester.pump();
      await tester.tap(modalPlus);
      await tester.pump();

      expect(
        find.descendant(
          of: find.byType(CustomerProductCustomizationSheet),
          matching: find.text('3'),
        ),
        findsOneWidget,
      );

      await tester.tap(find.text('TAMBAH KE KERANJANG'));
      await tester.pumpAndSettle();

      expect(find.byType(CustomerProductCustomizationSheet), findsNothing);
      expect(cart.totalItemsCount, 3);
      expect(find.textContaining('ditambahkan ke keranjang.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'MenuTab ProductCard + button opens modal, supports add-on pricing, +/- quantity, and Escape close on 360dp',
    (tester) async {
      tester.view.physicalSize = const Size(360 * 3, 780 * 3);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final cart = CartProvider();
      final menu = MenuProvider();
      await menu.init();

      await tester.pumpWidget(
        _wrapWithProviders(const CustomerMenuTab(), cart: cart, menu: menu),
      );
      await tester.pumpAndSettle();

      final coffiArenCard = find.ancestor(
        of: find.text('COFFI Aren'),
        matching: find.byType(CustomerProductCard),
      );
      await tester.scrollUntilVisible(
        coffiArenCard,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      final firstCardPlus = find.descendant(
        of: coffiArenCard,
        matching: find.byIcon(Icons.add_rounded),
      );
      await tester.tap(firstCardPlus);
      await tester.pumpAndSettle();

      expect(find.byType(CustomerProductCustomizationSheet), findsOneWidget);

      // Test Escape closes modal cleanly without modifying cart
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(CustomerProductCustomizationSheet), findsNothing);
      expect(cart.totalItemsCount, 0);

      // Re-open via '+' button, choose Hot + Less Sugar + Extra Shot + Qty 2
      await tester.tap(firstCardPlus);
      await tester.pumpAndSettle();

      final firstProduct = menu.products.firstWhere(
        (p) => p.name == 'COFFI Aren',
      );
      await tester.tap(find.text('Hot'));
      await tester.tap(find.text('LESS'));
      await tester.ensureVisible(find.text('Extra Shot'));
      await tester.tap(find.text('Extra Shot'));
      await tester.pump();

      final modalPlus = find.descendant(
        of: find.byType(CustomerProductCustomizationSheet),
        matching: find.byIcon(Icons.add_rounded),
      );
      final modalMinus = find.descendant(
        of: find.byType(CustomerProductCustomizationSheet),
        matching: find.byIcon(Icons.remove_rounded),
      );
      await tester.tap(modalPlus);
      await tester.pump();
      await tester.tap(modalPlus);
      await tester.pump();
      await tester.tap(modalMinus);
      await tester.pump();

      expect(
        find.descendant(
          of: find.byType(CustomerProductCustomizationSheet),
          matching: find.text('2'),
        ),
        findsOneWidget,
      );

      await tester.tap(find.text('TAMBAH KE KERANJANG'));
      await tester.pumpAndSettle();

      expect(cart.totalItemsCount, 2);
      expect(cart.items.first.unitPrice, firstProduct.price + 5000.0);
      expect(cart.items.first.notes, contains('Hot'));
      expect(cart.items.first.notes, contains('Less Sugar'));
      expect(cart.items.first.notes, contains('Extra Shot'));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Modal enforces stock limits, disables out-of-stock controls, and survives 2.0x text scale + keyboard inset without overflow',
    (tester) async {
      tester.view.physicalSize = const Size(360 * 3, 780 * 3);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final cart = CartProvider();
      final limitedDrink = ProductModel(
        id: 'p-limit-1',
        name: 'Cafe Latte',
        description: 'Classic Steamed Milk & Espresso',
        price: 32000,
        stock: 2,
        trackStock: true,
        isActive: true,
      );
      final soldOutPastry = ProductModel(
        id: 'p-sold-1',
        name: 'Butter Croissant',
        description: 'Pastry hangat',
        price: 25000,
        stock: 0,
        trackStock: true,
        isActive: true,
      );

      await tester.pumpWidget(
        _wrapWithProviders(
          Column(
            children: [
              CustomerProductCard(product: limitedDrink),
              SizedBox(
                height: 272,
                child: CustomerFavoriteCard(product: soldOutPastry),
              ),
            ],
          ),
          cart: cart,
        ),
      );
      await tester.pumpAndSettle();

      // Out-of-stock '+' button is disabled
      final soldOutPlus = find.descendant(
        of: find.byType(CustomerFavoriteCard),
        matching: find.byIcon(Icons.add_rounded),
      );
      await tester.tap(soldOutPlus);
      await tester.pumpAndSettle();
      expect(find.byType(CustomerProductCustomizationSheet), findsNothing);

      // Tapping sold-out card opens modal with disabled STOK HABIS CTA
      await tester.tap(find.text('Butter Croissant'));
      await tester.pumpAndSettle();
      expect(find.text('STOK HABIS'), findsOneWidget);
      expect(find.text('Stok sedang habis'), findsOneWidget);
      await tester.tap(find.text('STOK HABIS'));
      await tester.pump();
      expect(cart.totalItemsCount, 0);

      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();

      // Limited stock caps increment at 2 and shows Rp 64.000
      final limitedPlus = find.descendant(
        of: find.byType(CustomerProductCard),
        matching: find.byIcon(Icons.add_rounded),
      );
      await tester.tap(limitedPlus);
      await tester.pumpAndSettle();
      expect(find.text('Stok tersedia: 2'), findsOneWidget);

      final modalPlus = find.descendant(
        of: find.byType(CustomerProductCustomizationSheet),
        matching: find.byIcon(Icons.add_rounded),
      );
      await tester.tap(modalPlus);
      await tester.pump();
      await tester.tap(modalPlus);
      await tester.pump();

      expect(
        find.descendant(
          of: find.byType(CustomerProductCustomizationSheet),
          matching: find.text('2'),
        ),
        findsOneWidget,
      );
      expect(find.text('Rp 64.000'), findsOneWidget);

      await tester.tap(find.text('TAMBAH KE KERANJANG'));
      await tester.pumpAndSettle();
      expect(cart.totalItemsCount, 2);

      // Food modal under keyboard inset and 2.0x text scaling
      await tester.pumpWidget(
        _wrapWithProviders(
          MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 780),
              viewInsets: EdgeInsets.only(bottom: 260),
              textScaler: TextScaler.linear(2.0),
            ),
            child: CustomerProductCustomizationSheet(
              product: ProductModel(
                id: 'p-food-2',
                name: 'Almond Croissant',
                description: 'Pastry',
                price: 28000,
                stock: 5,
                trackStock: true,
                isActive: true,
              ),
            ),
          ),
          cart: cart,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('CATATAN PENYAJIAN (OPSIONAL)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Card add buttons meet 44x44 minimum tap target and render cleanly across 412dp and 768dp widths',
    (tester) async {
      final menu = MenuProvider();
      await menu.init();
      final cart = CartProvider();

      for (final screenSize in [
        const Size(412, 915),
        const Size(768, 1024),
      ]) {
        tester.view.physicalSize = screenSize * 2.0;
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          _wrapWithProviders(const CustomerMenuTab(), cart: cart, menu: menu),
        );
        await tester.pumpAndSettle();

        final plusButton = find.descendant(
          of: find.byType(CustomerProductCard).first,
          matching: find.byIcon(Icons.add_rounded),
        );
        final inkWell = tester.widget<InkWell>(
          find
              .ancestor(of: plusButton, matching: find.byType(InkWell))
              .first,
        );
        final inkSize = tester.getSize(find.byWidget(inkWell));
        expect(inkSize.width, greaterThanOrEqualTo(44.0));
        expect(inkSize.height, greaterThanOrEqualTo(44.0));

        await tester.tap(plusButton);
        await tester.pumpAndSettle();
        expect(find.byType(CustomerProductCustomizationSheet), findsOneWidget);

        // Modal +/- stepper targets are >= 44x44
        final modalPlus = find.descendant(
          of: find.byType(CustomerProductCustomizationSheet),
          matching: find.byIcon(Icons.add_rounded),
        );
        final modalMinus = find.descendant(
          of: find.byType(CustomerProductCustomizationSheet),
          matching: find.byIcon(Icons.remove_rounded),
        );
        final plusRect = tester.getSize(
          find.ancestor(of: modalPlus, matching: find.byType(InkWell)).first,
        );
        final minusRect = tester.getSize(
          find.ancestor(of: modalMinus, matching: find.byType(InkWell)).first,
        );
        expect(plusRect.width, greaterThanOrEqualTo(44.0));
        expect(plusRect.height, greaterThanOrEqualTo(44.0));
        expect(minusRect.width, greaterThanOrEqualTo(44.0));
        expect(minusRect.height, greaterThanOrEqualTo(44.0));

        await tester.tap(find.byIcon(Icons.close_rounded));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    },
  );
}
