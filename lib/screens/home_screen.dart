import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:tgsoft/models/bill_type.dart';
import 'package:tgsoft/providers/business_owner_provider.dart';
import 'package:tgsoft/screens/invoice_history_page.dart';
import 'package:tgsoft/themeData/colors.dart';
import 'package:provider/provider.dart';

import '../models/product.dart';
import '../providers/inventory_provider.dart';
import '../widgets/product_image.dart';

class HomeScreen extends StatefulWidget {
  final BillType invoiceType;
  final String title;
  final String cartTitle;

  const HomeScreen({
    super.key,
    required this.invoiceType,
    required this.title,
    required this.cartTitle,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (mounted) {
        Provider.of<BusinessOwnerProvider>(
          context,
          listen: false,
        ).loadProfileForCurrentUser();
      }
    });
  }

  void _openInvoiceHistory() {
    final ownerProvider = context.read<BusinessOwnerProvider>();
    final shopId = ownerProvider.shopId;
    if (shopId == null || shopId.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Business account is still loading. Please try again.'),
        ),
      );
      return;
    }

    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => InvoiceHistoryPage(
          shopId: shopId,
          businessOwner: ownerProvider.currentOwner,
        ),
      ),
    );
  }

  static Future<String?> _resolveShopBusinessName(String uid) async {
    try {
      final firestore = FirebaseFirestore.instance;

      final adminDoc = await firestore.collection('admins').doc(uid).get();
      if (adminDoc.exists) {
        final data = adminDoc.data();
        final assignedShopId =
            (data?['shopId'] ?? data?['businessId'] ?? data?['ownerId'])
                as String?;
        if (assignedShopId == null || assignedShopId.isEmpty) return null;
        final assignedOwner = await firestore
            .collection('business_owners')
            .doc(assignedShopId)
            .get();
        final businessName = assignedOwner.data()?['businessName'] as String?;
        return businessName?.isNotEmpty == true ? businessName : null;
      }

      // 1. Check business_owners/{uid}
      final ownerDoc = await firestore
          .collection('business_owners')
          .doc(uid)
          .get();
      if (ownerDoc.exists) {
        final data = ownerDoc.data();
        final linkedShopId =
            (data?['shopId'] ?? data?['businessId'] ?? data?['ownerId'])
                as String?;
        if (linkedShopId != null &&
            linkedShopId.isNotEmpty &&
            linkedShopId != uid) {
          final shopDoc = await firestore
              .collection('business_owners')
              .doc(linkedShopId)
              .get();
          if (shopDoc.exists) {
            final name =
                (shopDoc.data()?['businessName'] ??
                        shopDoc.data()?['shopName'] ??
                        shopDoc.data()?['name'])
                    as String?;
            if (name != null &&
                name.isNotEmpty &&
                name.toLowerCase() != 'admin') {
              return name;
            }
          }
        }
        final name =
            (data?['businessName'] ?? data?['shopName'] ?? data?['name'])
                as String?;
        if (name != null && name.isNotEmpty && name.toLowerCase() != 'admin') {
          return name;
        }
      }

      // 2. Check users/{uid} (User linked to shopId)
      final userDoc = await firestore.collection('users').doc(uid).get();
      if (userDoc.exists) {
        final data = userDoc.data();
        final shopId =
            (data?['shopId'] ?? data?['businessId'] ?? data?['ownerId'])
                as String?;
        if (shopId != null && shopId.isNotEmpty) {
          final shopDoc = await firestore
              .collection('business_owners')
              .doc(shopId)
              .get();
          if (shopDoc.exists) {
            final name =
                (shopDoc.data()?['businessName'] ??
                        shopDoc.data()?['shopName'] ??
                        shopDoc.data()?['name'])
                    as String?;
            if (name != null &&
                name.isNotEmpty &&
                name.toLowerCase() != 'admin') {
              return name;
            }
          }
        }
        final directName =
            (data?['businessName'] ?? data?['shopName']) as String?;
        if (directName != null &&
            directName.isNotEmpty &&
            directName.toLowerCase() != 'admin') {
          return directName;
        }
      }

      // 4. Check admin by email in admins collection
      final email = FirebaseAuth.instance.currentUser?.email;
      if (email != null && email.isNotEmpty) {
        final adminQuery = await firestore
            .collection('admins')
            .where('email', isEqualTo: email)
            .limit(1)
            .get();
        if (adminQuery.docs.isNotEmpty) {
          final data = adminQuery.docs.first.data();
          final shopId =
              (data['shopId'] ?? data['businessId'] ?? data['ownerId'])
                  as String?;
          if (shopId != null && shopId.isNotEmpty) {
            final shopDoc = await firestore
                .collection('business_owners')
                .doc(shopId)
                .get();
            if (shopDoc.exists) {
              final name =
                  (shopDoc.data()?['businessName'] ??
                          shopDoc.data()?['shopName'] ??
                          shopDoc.data()?['name'])
                      as String?;
              if (name != null &&
                  name.isNotEmpty &&
                  name.toLowerCase() != 'admin') {
                return name;
              }
            }
          }
          final directName =
              (data['businessName'] ?? data['shopName']) as String?;
          if (directName != null &&
              directName.isNotEmpty &&
              directName.toLowerCase() != 'admin') {
            return directName;
          }
        }
      }
    } catch (_) {}
    return null;
  }

  // NEED TO BE MAINTAINED AS STATE
  final Set<String> _selectedBrands = {};
  final Set<String> _selectedCategories = {};
  final Set<String> _selectedSubCategories = {};

  final List<Color> _colors = [
    AppColors.brand500,
    AppColors.brand700,
    AppColors.brand600,
    AppColors.brand400,
    AppColors.brand200,
  ];

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final screenHeight = MediaQuery.of(context).size.height;
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        leading: Navigator.canPop(context)
            ? IconButton(
                onPressed: () {
                  Navigator.pop(context);
                },
                icon: const Icon(Icons.arrow_back, color: Colors.white),
              )
            : null,
        title: Consumer<BusinessOwnerProvider>(
          builder: (context, ownerProvider, _) {
            final uid = FirebaseAuth.instance.currentUser?.uid;
            final cachedName = ownerProvider.businessName;

            Widget buildTitle(String name) {
              return Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              );
            }

            if (cachedName != null &&
                cachedName.isNotEmpty &&
                cachedName.toLowerCase() != 'admin') {
              return buildTitle(cachedName);
            }

            if (uid == null) {
              return buildTitle('TGSoft');
            }

            return FutureBuilder<String?>(
              future: _resolveShopBusinessName(uid),
              builder: (context, snapshot) {
                final resolved = snapshot.data;
                if (resolved != null &&
                    resolved.isNotEmpty &&
                    resolved.toLowerCase() != 'admin') {
                  return buildTitle(resolved);
                }
                return buildTitle('TGSoft');
              },
            );
          },
        ),
        centerTitle: true,
        flexibleSpace: AppbarWidget(),
        actions: [
          IconButton(
            tooltip: 'Invoice History',
            onPressed: _openInvoiceHistory,
            icon: const Icon(Icons.history, color: Colors.white),
          ),
        ],
      ),
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: GestureDetector(
          onTap: () => FocusScope.of(context).unfocus(),
          child: Column(
            children: [
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: screenWidth * 0.04,
                  vertical: screenHeight * 0.015,
                ),
                child: TextField(
                  controller: _searchController,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: 'Search by name, brand, category...',
                    prefixIcon: const Icon(
                      Icons.search,
                      color: AppColors.primary,
                    ),
                    suffixIcon: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_searchController.text.isNotEmpty)
                          IconButton(
                            icon: const Icon(Icons.clear, size: 18),
                            onPressed: () {
                              _searchController.clear();
                              setState(() {});
                            },
                          ),
                        IconButton(
                          icon: const Icon(
                            Icons.filter_list,
                            color: Colors.black,
                          ),
                          onPressed: _showFiltersDialog,
                        ),
                      ],
                    ),
                    suffixIconConstraints: const BoxConstraints(
                      minWidth: 0,
                      minHeight: 0,
                    ),
                    filled: true,
                    fillColor: AppColors.accent,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide.none,
                    ),
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: screenWidth * 0.04,
                      vertical: screenHeight * 0.015,
                    ),
                  ),
                ),
              ),

              SizedBox(height: screenHeight * 0.01),

              /// PRODUCT GRID
              Expanded(
                child: Consumer<InventoryProvider>(
                  builder: (context, provider, _) {
                    List<Product> products = provider.products;

                    // 🔎 SEARCH LOGIC (multi-field)
                    if (_searchController.text.isNotEmpty) {
                      final query = _searchController.text.toLowerCase();

                      products = products
                          .where(
                            (p) =>
                                p.name.toLowerCase().contains(query) ||
                                p.brand.toLowerCase().contains(query) ||
                                p.category.toLowerCase().contains(query) ||
                                p.subcategory.toLowerCase().contains(query) ||
                                p.code.toLowerCase().contains(query),
                          )
                          .toList();
                    }

                    // 🏷 BRAND FILTER
                    if (_selectedBrands.isNotEmpty) {
                      products = products
                          .where((p) => _selectedBrands.contains(p.brand))
                          .toList();
                    }

                    // 📂 CATEGORY FILTER
                    if (_selectedCategories.isNotEmpty) {
                      products = products
                          .where(
                            (p) => _selectedCategories.contains(p.category),
                          )
                          .toList();
                    }

                    // 📁 SUBCATEGORY FILTER
                    if (_selectedSubCategories.isNotEmpty) {
                      products = products
                          .where(
                            (p) =>
                                _selectedSubCategories.contains(p.subcategory),
                          )
                          .toList();
                    }

                    if (products.isEmpty) {
                      return const Center(child: Text("No Products Found"));
                    }

                    return GridView.builder(
                      padding: const EdgeInsets.all(12),
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            childAspectRatio: 0.72,
                            crossAxisSpacing: 10,
                            mainAxisSpacing: 10,
                          ),
                      itemCount: products.length,
                      itemBuilder: (context, index) {
                        final product = products[index];

                        return GestureDetector(
                          onTap: product.isOutOfStock
                              ? null
                              : () {
                                  provider.addToCart(product);
                                },
                          child: Card(
                            color: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                              side: BorderSide(
                                color: _colors[index % _colors.length],
                              ),
                            ),
                            elevation: 1,
                            child: Padding(
                              padding: const EdgeInsets.all(8),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  /// PRODUCT NAME
                                  Text(
                                    product.name,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 22,
                                      color: Colors.black,
                                    ),
                                  ),

                                  const SizedBox(height: 5),

                                  /// IMAGE (Flexible instead of fixed size)
                                  Expanded(
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(10),
                                      child: ProductImage(
                                        imagePath: product.imagePath,
                                        width: double.infinity,
                                        fit: BoxFit.fill,
                                      ),
                                    ),
                                  ),

                                  const SizedBox(height: 6),

                                  /// PRICE
                                  Text(
                                    "₹${product.sellingPrice}",
                                    maxLines: 1,
                                    style: TextStyle(
                                      color: AppColors.brand500,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 25,
                                    ),
                                  ),

                                  const SizedBox(height: 6),

                                  /// STOCK STATUS
                                  if (product.isOutOfStock)
                                    const Text(
                                      "Out of Stock",
                                      style: TextStyle(color: AppColors.error),
                                    )
                                  else if (product.isLowStock)
                                    const Text(
                                      "Low Stock",
                                      style: TextStyle(
                                        color: AppColors.warning,
                                      ),
                                    ),

                                  const SizedBox(height: 4),

                                  Text("${product.quantity} in stock"),

                                  const SizedBox(height: 6),

                                  /// BUTTON
                                  // SizedBox(
                                  //   width: double.infinity,
                                  //   child: ElevatedButton(
                                  //
                                  //     onPressed: product.isOutOfStock
                                  //         ? null
                                  //         : () {
                                  //       provider.addToCart(product);
                                  //     },
                                  //     child: const Text("Add to Cart"),
                                  //   ),
                                  // ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ===========================
  // FILTER DIALOG
  // ===========================

  void _showFiltersDialog() {
    print('UID: ${FirebaseAuth.instance.currentUser!.uid}');

    final provider = Provider.of<InventoryProvider>(context, listen: false);

    final brands = provider.products.map((e) => e.brand).toSet().toList();
    final categories = provider.products
        .map((e) => e.category)
        .toSet()
        .toList();
    final subCategories = provider.products
        .map((e) => e.subcategory)
        .toSet()
        .toList();

    showDialog(
      context: context,
      builder: (_) {
        return StatefulBuilder(
          builder: (context, dialogSetState) {
            return AlertDialog(
              title: const Text("Filter Products"),
              content: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text("Brands"),
                    Wrap(
                      spacing: 6,
                      children: brands.map((brand) {
                        return FilterChip(
                          label: Text(brand),
                          selected: _selectedBrands.contains(brand),
                          onSelected: (val) {
                            dialogSetState(() {
                              val
                                  ? _selectedBrands.add(brand)
                                  : _selectedBrands.remove(brand);
                            });
                          },
                        );
                      }).toList(),
                    ),

                    const SizedBox(height: 15),

                    const Text("Categories"),
                    Wrap(
                      spacing: 6,
                      children: categories.map((cat) {
                        return FilterChip(
                          label: Text(cat),
                          selected: _selectedCategories.contains(cat),
                          onSelected: (val) {
                            dialogSetState(() {
                              val
                                  ? _selectedCategories.add(cat)
                                  : _selectedCategories.remove(cat);
                            });
                          },
                        );
                      }).toList(),
                    ),

                    const SizedBox(height: 15),

                    const Text("Sub Categories"),
                    Wrap(
                      spacing: 6,
                      children: subCategories.map((sub) {
                        return FilterChip(
                          label: Text(sub),
                          selected: _selectedSubCategories.contains(sub),
                          onSelected: (val) {
                            dialogSetState(() {
                              val
                                  ? _selectedSubCategories.add(sub)
                                  : _selectedSubCategories.remove(sub);
                            });
                          },
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () {
                    _selectedBrands.clear();
                    _selectedCategories.clear();
                    _selectedSubCategories.clear();
                    Navigator.pop(context);
                    setState(() {});
                  },
                  child: const Text(
                    "Clear",
                    style: TextStyle(color: AppColors.error),
                  ),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.brand500,
                  ),
                  onPressed: () {
                    Navigator.pop(context);
                    setState(() {});
                  },
                  child: const Text(
                    "Apply",
                    style: TextStyle(color: Colors.white),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
