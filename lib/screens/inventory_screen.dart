import 'package:flutter/material.dart';
import 'package:tgsoft/screens/product_page.dart';
import 'package:tgsoft/screens/purchase_page.dart';
import 'package:tgsoft/themeData/colors.dart';

import 'add_product_screen.dart';
import 'dealers_page.dart';

class InventoryScreen extends StatefulWidget {
  const InventoryScreen({super.key});

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> {
  int _selectedIndex = 0;

  final List<Widget> _pages = const [
    ProductsPage(),
    PurchasesPage(),
    DealersPage(),
  ];

  final List<String> _titles = ["Products", "Purchases (Inward)", "Dealers"];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: Text(
          _titles[_selectedIndex],
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        flexibleSpace: AppbarWidget(),
        centerTitle: true,
        backgroundColor: AppColors.brand500,
        actions: [
          if (_selectedIndex == 0)
            IconButton(
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const AddProductScreen()),
                );
              },
              icon: Icon(Icons.add_box),
            ),
        ],
      ),
      body: IndexedStack(index: _selectedIndex, children: _pages),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              AppColors.brand700,
              AppColors.brand600,
              AppColors.brand500,
              AppColors.brand400,
            ],
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
          ),
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(20),
            topRight: Radius.circular(20),
          ),
        ),
        child: BottomNavigationBar(
          currentIndex: _selectedIndex,
          backgroundColor: Colors.transparent,
          selectedItemColor: Colors.white,
          unselectedItemColor: Colors.grey,
          type: BottomNavigationBarType.fixed,
          onTap: (index) {
            setState(() {
              _selectedIndex = index;
            });
          },
          items: const [
            BottomNavigationBarItem(
              icon: Icon(Icons.inventory_2),
              label: "Products",
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.shopping_cart),
              label: "Purchases",
            ),
            BottomNavigationBarItem(icon: Icon(Icons.store), label: "Dealers"),
          ],
        ),
      ),
    );
  }
}
