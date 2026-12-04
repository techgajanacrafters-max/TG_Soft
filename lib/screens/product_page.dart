import 'package:flutter/material.dart';
import 'package:tgsoft/themeData/colors.dart';
import 'package:provider/provider.dart';

import '../models/product.dart';
import '../providers/inventory_provider.dart';
import '../widgets/product_image.dart';
import 'edit_product_screen.dart';
import 'package:tgsoft/widgets/global_loading_animation.dart';

class ProductsPage extends StatefulWidget {
  const ProductsPage({super.key});

  @override
  State<ProductsPage> createState() => _ProductsPageState();
}

class _ProductsPageState extends State<ProductsPage> {
  // ✅ Search Controller
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();

    // ✅ Add listener for search
    _searchController.addListener(() {
      setState(() {
        _searchQuery = _searchController.text.toLowerCase().trim();
      });
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  // ✅ Filter products based on search query
  List<Product> _getFilteredProducts(List<Product> products) {
    if (_searchQuery.isEmpty) {
      return products;
    }

    return products.where((product) {
      final nameMatches = product.name.toLowerCase().contains(_searchQuery);
      final codeMatches = product.code.toLowerCase().contains(_searchQuery);
      return nameMatches || codeMatches;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<InventoryProvider>(context);

    // Get filtered products
    final filteredProducts = _getFilteredProducts(provider.products);

    // Calculate total and low stock from filtered products
    final totalProducts = filteredProducts.length;
    final lowStockCount = filteredProducts.where((p) => p.isLowStock).length;

    return Column(
      children: [
        // HEADER: Total & Low Stock
        // -------------------------------
        Container(
          padding: const EdgeInsets.all(12),
          color: Colors.grey.shade200,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text("Total Products: $totalProducts"),
              Text("Low Stock: $lowStockCount"),
            ],
          ),
        ),

        // -------------------------------
        // ✅ SEARCH BAR
        // -------------------------------
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: TextField(
            controller: _searchController,
            decoration: InputDecoration(
              hintText: 'Search by name or code...',
              prefixIcon: const Icon(Icons.search, color: Colors.grey),
              suffixIcon: _searchQuery.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear, color: Colors.grey),
                      onPressed: () {
                        _searchController.clear();
                      },
                    )
                  : null,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: Colors.grey.shade300),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: Colors.grey.shade300),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(
                  color: AppColors.brand500,
                  width: 2,
                ),
              ),
              filled: true,
              fillColor: Colors.white,
              contentPadding: const EdgeInsets.symmetric(vertical: 0),
            ),
          ),
        ),

        // -------------------------------
        // ADD PRODUCT BUTTON
        // -------------------------------
        // Padding(
        //   padding: const EdgeInsets.all(12),
        //   child: ElevatedButton.icon(
        //     onPressed: () {
        //       Navigator.push(
        //         context,
        //         MaterialPageRoute(builder: (_) => const AddProductScreen()),
        //       );
        //     },
        //     icon: const Icon(Icons.add, color: Colors.white),
        //     label: const Text("Add Product", style: TextStyle(color: Colors.white)),
        //     style: ElevatedButton.styleFrom(
        //       backgroundColor: AppColors.brand600,
        //       minimumSize: const Size(double.infinity, 45),
        //     ),
        //   ),
        // ),

        // -------------------------------
        // PRODUCT LIST
        // -------------------------------
        Expanded(
          child: RefreshIndicator(
            onRefresh: provider.retryProducts,
            child: ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              itemCount: filteredProducts.isEmpty
                  ? 1
                  : filteredProducts.length +
                        (provider.productLoadError != null ? 1 : 0),
              itemBuilder: (context, index) {
                if (filteredProducts.isEmpty) {
                  final Widget emptyContent;
                  if (provider.isLoadingProducts &&
                      !provider.hasLoadedInitialProductBatch) {
                    emptyContent = const GlobalLoadingAnimation();
                  } else if (provider.productLoadError != null) {
                    emptyContent = Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          provider.productLoadError!,
                          textAlign: TextAlign.center,
                        ),
                        TextButton(
                          onPressed: provider.retryProducts,
                          child: const Text('Retry'),
                        ),
                      ],
                    );
                  } else {
                    emptyContent = Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _searchQuery.isEmpty
                              ? Icons.inventory_2_outlined
                              : Icons.search_off,
                          size: 80,
                          color: Colors.grey.shade400,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          _searchQuery.isEmpty
                              ? "Product List Will Appear Here"
                              : "No products found for '$_searchQuery'",
                          style: TextStyle(
                            fontSize: 16,
                            color: Colors.grey.shade600,
                          ),
                        ),
                        if (_searchQuery.isNotEmpty)
                          TextButton(
                            onPressed: _searchController.clear,
                            child: const Text('Clear Search'),
                          ),
                      ],
                    );
                  }
                  return SizedBox(
                    height: 300,
                    child: Center(child: emptyContent),
                  );
                }

                if (index >= filteredProducts.length) {
                  if (provider.productLoadError != null) {
                    return Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          Text(provider.productLoadError!),
                          TextButton(
                            onPressed: provider.retryProducts,
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                    );
                  }
                  return const SizedBox.shrink();
                }

                final product = filteredProducts[index];
                return Card(
                  elevation: 1,
                  margin: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(15),
                    side: const BorderSide(color: AppColors.brand900, width: 1),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // 🔹 Product Image
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: ProductImage(
                            imagePath: product.imagePath,
                            width: 90,
                            height: 90,
                          ),
                        ),

                        const SizedBox(width: 12),

                        // 🔹 Product Details
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              /// Product Name
                              Text(
                                product.name,
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const Divider(),

                              const SizedBox(height: 4),

                              /// Code & Brand
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.brand100,
                                  border: Border.all(color: Colors.black),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  "Code: ${product.code}",
                                  style: const TextStyle(
                                    color: Colors.black,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 6),

                              /// Brand
                              Text("Brand: ${product.brand}"),

                              const SizedBox(height: 4),

                              /// Category
                              Text(
                                "Category: ${product.category} > ${product.subcategory}",
                              ),

                              const SizedBox(height: 6),

                              /// Quantity
                              Text(
                                "Quantity: ${product.quantity}",
                                style: TextStyle(
                                  color: product.isLowStock
                                      ? AppColors.error
                                      : AppColors.success,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),

                              const SizedBox(height: 6),

                              /// Price Section
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    "CP: ₹${product.costPrice.toStringAsFixed(2)}",
                                  ),
                                  Text(
                                    "SP: ₹${product.sellingPrice.toStringAsFixed(2)}",
                                  ),
                                ],
                              ),
                              const Divider(),

                              const SizedBox(height: 4),

                              /// Profit
                              Text(
                                "Profit: ₹${product.profit.toStringAsFixed(2)} "
                                "(${product.profitPercentage.toStringAsFixed(1)}%)",
                                style: TextStyle(
                                  color: product.profit >= 0
                                      ? AppColors.success
                                      : AppColors.error,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),

                        Column(
                          children: [
                            // 🔹 Delete Button
                            IconButton(
                              icon: const Icon(
                                Icons.delete,
                                color: AppColors.error,
                              ),
                              onPressed: () {
                                showDialog(
                                  context: context,
                                  builder: (context) => AlertDialog(
                                    title: const Text('Delete Product'),
                                    content: Text(
                                      'Are you sure you want to delete "${product.name}"?',
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () => Navigator.pop(context),
                                        child: const Text('Cancel'),
                                      ),
                                      TextButton(
                                        onPressed: () async {
                                          try {
                                            await provider.deleteProduct(
                                              product.id,
                                            );
                                          } catch (error) {
                                            if (!context.mounted) return;
                                            ScaffoldMessenger.of(
                                              context,
                                            ).showSnackBar(
                                              SnackBar(
                                                content: Text(
                                                  'Unable to delete product: $error',
                                                ),
                                              ),
                                            );
                                            return;
                                          }
                                          if (!context.mounted) return;
                                          Navigator.pop(context);
                                          ScaffoldMessenger.of(
                                            context,
                                          ).showSnackBar(
                                            const SnackBar(
                                              content: Text(
                                                'Product deleted successfully',
                                              ),
                                              backgroundColor: AppColors.error,
                                            ),
                                          );
                                        },
                                        child: const Text(
                                          'Delete',
                                          style: TextStyle(
                                            color: AppColors.error,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                            IconButton(
                              icon: const Icon(
                                Icons.edit,
                                color: AppColors.brand500,
                              ),
                              onPressed: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) =>
                                        EditProductScreen(product: product),
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

// import 'dart:io';
//
// import 'package:flutter/material.dart';
// import 'package:provider/provider.dart';
// import '../providers/inventory_provider.dart';
// import 'add_product_screen.dart';
// import 'edit_product_screen.dart';
//
// class ProductsPage extends StatefulWidget {
//   const ProductsPage({super.key});
//
//   @override
//   State<ProductsPage> createState() => _ProductsPageState();
// }
//
// class _ProductsPageState extends State<ProductsPage> {
//
//   final ScrollController _scrollController = ScrollController();
//
//   @override
//   void initState() {
//     super.initState();
//
//     Future.microtask(() {
//       Provider.of<InventoryProvider>(context, listen: false)
//           .loadMoreProducts();
//     });
//
//     _scrollController.addListener(() {
//
//       if (_scrollController.position.pixels >=
//           _scrollController.position.maxScrollExtent - 200) {
//
//         Provider.of<InventoryProvider>(context, listen: false)
//             .loadMoreProducts();
//
//       }
//
//     });
//
//   }
//
//   @override
//   Widget build(BuildContext context) {
//     final provider = Provider.of<InventoryProvider>(context);
//
//     // Calculate total and low stock
//     final totalProducts = provider.products.length;
//     final lowStockCount = provider.products.where((p) => p.isLowStock).length;
//
//     return Column(
//       children: [
//         // HEADER: Total & Low Stock
//         // -------------------------------
//         Container(
//           padding: const EdgeInsets.all(12),
//           color: Colors.grey.shade200,
//           child: Row(
//             mainAxisAlignment: MainAxisAlignment.spaceBetween,
//             children: [
//               Text("Total Products: $totalProducts"),
//               Text("Low Stock: $lowStockCount"),
//             ],
//           ),
//         ),
//
//         // -------------------------------
//         // ADD PRODUCT BUTTON
//         // -------------------------------
//         Padding(
//           padding: const EdgeInsets.all(12),
//           child: ElevatedButton.icon(
//             onPressed: () {
//               Navigator.push(
//                 context,
//                 MaterialPageRoute(builder: (_) => const AddProductScreen()),
//               );
//             },
//             icon: const Icon(Icons.add, color: Colors.white,),
//             label: const Text("Add Product", style: TextStyle(color: Colors.white),),
//             style: ElevatedButton.styleFrom(
//               backgroundColor: AppColors.brand600,
//               minimumSize: const Size(double.infinity, 45),
//             ),
//           ),
//         ),
//
//         // -------------------------------
//         // PRODUCT LIST
//         // -------------------------------
//         Expanded(
//           child: provider.products.isEmpty
//               ? const Center(
//                   child: Text(
//                     "Product List Will Appear Here",
//                     style: TextStyle(fontSize: 16),
//                   ),
//                 )
//               : ListView.builder(
//             controller: _scrollController,
//             itemCount: provider.products.length +
//                 (provider.hasMoreProducts ? 1 : 0),
//             itemBuilder: (context, index) {
//
//               if (index == provider.products.length) {
//                 return const Padding(
//                   padding: EdgeInsets.all(16),
//                   child: Center(child: CircularProgressIndicator()),
//                 );
//               }
//
//               final product = provider.products[index];
//                     return Card(
//                       elevation: 1,
//                       margin: const EdgeInsets.symmetric(
//                         horizontal: 12,
//                         vertical: 8,
//                       ),
//                       shape: RoundedRectangleBorder(
//                         borderRadius: BorderRadius.circular(15),
//                         side: const BorderSide(
//                           color: AppColors.brand900,
//                           width: 1,
//                         ),
//                       ),
//                       child: Padding(
//                         padding: const EdgeInsets.all(12),
//                         child: Row(
//                           crossAxisAlignment: CrossAxisAlignment.start,
//                           children: [
//                             // 🔹 Product Image
//                             ClipRRect(
//                               borderRadius: BorderRadius.circular(10),
//                               child:
//                                   product.imagePath != null &&
//                                       product.imagePath!.isNotEmpty
//                                   ? Image.file(
//                                       File(product.imagePath!),
//                                       width: 90,
//                                       height: 90,
//                                       fit: BoxFit.cover,
//                                     )
//                                   : Container(
//                                       width: 90,
//                                       height: 90,
//                                       color: Colors.grey.shade200,
//                                       child: const Icon(
//                                         Icons.inventory_2,
//                                         size: 40,
//                                         color: Colors.grey,
//                                       ),
//                                     ),
//                             ),
//
//                             const SizedBox(width: 12),
//
//                             // 🔹 Product Details
//                             Expanded(
//                               child: Column(
//                                 crossAxisAlignment: CrossAxisAlignment.start,
//                                 children: [
//                                   /// Product Name
//                                   Text(
//                                     product.name,
//                                     style: const TextStyle(
//                                       fontSize: 16,
//                                       fontWeight: FontWeight.bold,
//                                     ),
//                                   ),
//                                   const Divider(),
//
//                                   const SizedBox(height: 4),
//
//                                   /// Code & Brand
//                                   Container(
//                                     padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
//                                     decoration: BoxDecoration(
//                                       color: AppColors.brand100, // Light blue background
//                                       border: Border.all(color: Colors.black),
//                                       borderRadius: BorderRadius.circular(6), // Pill shape
//                                     ),
//                                     child: Text(
//                                       "Code: ${product.code}",
//                                       style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold),
//                                     ),
//                                   ),
//                                   const SizedBox(height: 6),
//
//                                   /// Brand
//
//                                   Text("Brand: ${product.brand}"),
//
//                                   const SizedBox(height: 4),
//
//                                   /// Category
//                                   Text(
//                                     "Category: ${product.category} > ${product.subcategory}",
//                                   ),
//
//                                   const SizedBox(height: 6),
//
//                                   /// Quantity
//                                   Text(
//                                     "Quantity: ${product.quantity}",
//                                     style: TextStyle(
//                                       color: product.isLowStock
//                                           ? AppColors.brand700
//                                           : AppColors.brand600,
//                                       fontWeight: FontWeight.bold,
//                                     ),
//                                   ),
//
//                                   const SizedBox(height: 6),
//
//                                   /// Price Section
//                                   Row(
//                                     mainAxisAlignment:
//                                         MainAxisAlignment.spaceBetween,
//                                     children: [
//                                       Text(
//                                         "CP: ₹${product.costPrice.toStringAsFixed(2)}",
//                                       ),
//                                       Text(
//                                         "SP: ₹${product.sellingPrice.toStringAsFixed(2)}",
//                                       ),
//                                     ],
//                                   ),
//                                   const Divider(),
//
//                                   const SizedBox(height: 4),
//
//                                   /// Profit
//                                   Text(
//                                     "Profit: ₹${product.profit.toStringAsFixed(2)} "
//                                     "(${product.profitPercentage.toStringAsFixed(1)}%)",
//                                     style: TextStyle(
//                                       color: product.profit >= 0
//                                           ? AppColors.brand600
//                                           : AppColors.brand700,
//                                       fontWeight: FontWeight.w600,
//                                     ),
//                                   ),
//                                 ],
//                               ),
//                             ),
//
//                             Column(
//                               children: [
//                                 // 🔹 Delete Button
//                                 IconButton(
//                                   icon: const Icon(
//                                     Icons.delete,
//                                     color: AppColors.brand700,
//                                   ),
//                                   onPressed: () {
//                                     provider.deleteProduct(product.id);
//                                   },
//                                 ),
//                                 IconButton(
//                                   icon: const Icon(
//                                     Icons.edit,
//                                     color: AppColors.brand600,
//                                   ),
//                                   onPressed: () {
//                                     Navigator.push(
//                                       context,
//                                       MaterialPageRoute(
//                                         builder: (_) =>
//                                             EditProductScreen(product: product),
//                                       ),
//                                     );
//                                   },
//                                 ),
//                               ],
//                             ),
//                           ],
//                         ),
//                       ),
//                     );
//                     // return Card(
//                     //   margin: const EdgeInsets.symmetric(
//                     //       horizontal: 12, vertical: 6),
//                     //   child: ListTile(
//                     //     title: Text(product.name),
//                     //     subtitle: Text(
//                     //         "Qty: ${product.quantity} | Selling: ₹${product.sellingPrice.toStringAsFixed(2)}"),
//                     //     leading: product.isLowStock
//                     //         ? const Icon(Icons.warning, color: AppColors.brand700)
//                     //         : null,
//                     //     onTap: () {
//                     //       Navigator.push(
//                     //         context,
//                     //         MaterialPageRoute(
//                     //           builder: (_) => EditProductScreen(product: product),
//                     //         ),
//                     //       );
//                     //     },
//                     //     trailing: IconButton(
//                     //       icon: const Icon(Icons.delete, color: AppColors.brand700),
//                     //       onPressed: () {
//                     //         provider.deleteProduct(product.id);
//                     //       },
//                     //     ),
//                     //   ),
//                     //
//                     // );
//                   },
//                 ),
//         ),
//       ],
//     );
//   }
// }
