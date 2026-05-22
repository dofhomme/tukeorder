import 'package:flutter/material.dart';

import 'product_list_screen.dart';

/// 底部栏：我的商品
class MyProductsTabScreen extends StatelessWidget {
  const MyProductsTabScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const ProductListScreen(embedded: true);
  }
}
