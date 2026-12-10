import 'package:coffi/core/theme/app_theme.dart';
import 'package:coffi/models/product_model.dart';
import 'package:coffi/providers/cart_provider.dart';
import 'package:coffi/providers/menu_provider.dart';
import 'package:coffi/services/supabase_service.dart';
import 'package:coffi/views/customer/widgets/favorite_heart_button.dart';
import 'package:coffi/views/kasir/widgets/item_modifier_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

Widget _wrapKasirHost({
  required ProductModel product,
  required CartProvider cart,
  MenuProvider? menu,
}) {
  final providers = [
    ChangeNotifierProvider<CartProvider>.value(value: cart),
    if (menu != null) ChangeNotifierProvider<MenuProvider>.value(value: menu),
  ];

  return MultiProvider(
    providers: providers,
    child: MaterialApp(
      theme: AppTheme.lightTheme,
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () => ItemModifierSheet.show(context, product),
              child: const Text('Buka Modal Kasir'),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await SupabaseService.instance.initialize();
  });

  testWidgets(
    'ItemModifierSheet mirrors customer modal UI, supports options/add-ons/qty/Escape, and omits favorite button',
    (tester) async {
      tester.view.physicalSize = const Size(360 * 3, 780 * 3);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final cart = CartProvider();
      final menu = MenuProvider();
      await menu.init();

      final product = ProductModel(
        id: 'kasir-coffi-aren',
        name: 'COFFI Aren',
        description:
            'Espresso khas COFFI dengan paduan susu segar dan gula aren asli yang creamy.',
        price: 22000,
        stock: 3,
        trackStock: true,
        isActive: true,
        imageUrl: 'assets/images/products/coffi_aren.png',
      );

      await tester.pumpWidget(
        _wrapKasirHost(product: product, cart: cart, menu: menu),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Buka Modal Kasir'));
      await tester.pumpAndSettle();

      expect(find.byType(ItemModifierSheet), findsOneWidget);
      expect(find.byType(FavoriteHeartButton), findsNothing);
      expect(find.text('COFFI Aren'), findsOneWidget);
      expect(find.text('TEMPERATURE'), findsOneWidget);
      expect(find.text('SUGAR LEVEL'), findsOneWidget);
      expect(find.text('ADD-ONS'), findsOneWidget);
      expect(find.text('Stok tersedia: 3'), findsOneWidget);

      // Escape dismisses modal without changing cart
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(ItemModifierSheet), findsNothing);
      expect(cart.totalItemsCount, 0);

      // Re-open and test every interactive option
      await tester.tap(find.text('Buka Modal Kasir'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Hot'));
      await tester.tap(find.text('LESS'));
      await tester.ensureVisible(find.text('Extra Shot'));
      await tester.tap(find.text('Extra Shot'));
      await tester.ensureVisible(find.text('Oat Milk'));
      await tester.tap(find.text('Oat Milk'));
      await tester.pump();

      // Increment up to stock limit (3), extra tap stays capped at 3
      final plusIcon = find.descendant(
        of: find.byType(ItemModifierSheet),
        matching: find.byIcon(Icons.add_rounded),
      );
      final minusIcon = find.descendant(
        of: find.byType(ItemModifierSheet),
        matching: find.byIcon(Icons.remove_rounded),
      );
      final plusSize = tester.getSize(
        find.ancestor(of: plusIcon, matching: find.byType(InkWell)).first,
      );
      final minusSize = tester.getSize(
        find.ancestor(of: minusIcon, matching: find.byType(InkWell)).first,
      );
      expect(plusSize.width, greaterThanOrEqualTo(44.0));
      expect(plusSize.height, greaterThanOrEqualTo(44.0));
      expect(minusSize.width, greaterThanOrEqualTo(44.0));
      expect(minusSize.height, greaterThanOrEqualTo(44.0));

      await tester.tap(plusIcon);
      await tester.pump();
      await tester.tap(plusIcon);
      await tester.pump();
      await tester.tap(plusIcon); // should cap at stock=3
      await tester.pump();
      expect(
        find.descendant(
          of: find.byType(ItemModifierSheet),
          matching: find.text('3'),
        ),
        findsOneWidget,
      );

      // Decrement to 2 -> (22.000 + 5.000 + 10.000) * 2 = 74.000
      await tester.tap(minusIcon);
      await tester.pump();
      expect(find.text('Rp 74.000'), findsOneWidget);

      await tester.tap(find.text('TAMBAH KE KERANJANG'));
      await tester.pumpAndSettle();

      expect(find.byType(ItemModifierSheet), findsNothing);
      expect(cart.totalItemsCount, 2);
      expect(cart.items.first.unitPrice, 37000.0);
      expect(cart.items.first.notes, contains('Hot'));
      expect(cart.items.first.notes, contains('Less Sugar'));
      expect(cart.items.first.notes, contains('Extra Shot'));
      expect(cart.items.first.notes, contains('Oat Milk'));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'ItemModifierSheet handles food note, out-of-stock state, 2.0x text scale, and 412dp/768dp viewports without overflow',
    (tester) async {
      final cart = CartProvider();

      // Sold-out product disables CTA and keeps cart empty
      final soldOut = ProductModel(
        id: 'kasir-soldout',
        name: 'Butter Croissant',
        price: 25000,
        stock: 0,
        trackStock: true,
        isActive: true,
      );

      for (final screenSize in [
        const Size(412, 915),
        const Size(768, 1024),
      ]) {
        tester.view.physicalSize = screenSize * 2.0;
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(_wrapKasirHost(product: soldOut, cart: cart));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Buka Modal Kasir'));
        await tester.pumpAndSettle();

        expect(find.text('CATATAN PENYAJIAN (OPSIONAL)'), findsOneWidget);
        expect(find.text('Stok sedang habis'), findsOneWidget);
        expect(find.text('STOK HABIS'), findsOneWidget);

        await tester.tap(find.text('STOK HABIS'));
        await tester.pump();
        expect(cart.totalItemsCount, 0);

        await tester.tap(find.byIcon(Icons.close_rounded));
        await tester.pumpAndSettle();
        expect(find.byType(ItemModifierSheet), findsNothing);
        expect(tester.takeException(), isNull);
      }

      // 2.0x text scale + keyboard inset
      await tester.pumpWidget(
        MultiProvider(
          providers: [ChangeNotifierProvider<CartProvider>.value(value: cart)],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: MediaQuery(
                data: const MediaQueryData(
                  size: Size(360, 780),
                  viewInsets: EdgeInsets.only(bottom: 260),
                  textScaler: TextScaler.linear(2.0),
                ),
                child: ItemModifierSheet(
                  product: ProductModel(
                    id: 'kasir-food-2',
                    name: 'Almond Croissant',
                    price: 28000,
                    stock: 5,
                    trackStock: true,
                    isActive: true,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Almond Croissant'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
