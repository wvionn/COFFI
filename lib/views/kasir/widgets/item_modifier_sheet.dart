import 'package:flutter/material.dart';
import '../../../models/product_model.dart';
import '../../customer/widgets/customer_product_customization_sheet.dart';

class ItemModifierSheet extends StatelessWidget {
  final ProductModel product;

  const ItemModifierSheet({super.key, required this.product});

  static Future<void> show(BuildContext context, ProductModel product) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ItemModifierSheet(product: product),
    );
  }

  @override
  Widget build(BuildContext context) {
    return CustomerProductCustomizationSheet(
      product: product,
      showFavoriteButton: false,
    );
  }
}
