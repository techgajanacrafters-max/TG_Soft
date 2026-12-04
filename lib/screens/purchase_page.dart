import 'package:flutter/material.dart';
import 'package:tgsoft/themeData/colors.dart';
import 'package:tgsoft/screens/view_invoice_screen.dart';
import 'package:provider/provider.dart';

import '../../providers/inventory_provider.dart';
import '../../models/purchase_invoice.dart';
import 'add_purchase_screen.dart';

class PurchasesPage extends StatefulWidget {
  const PurchasesPage({super.key});

  @override
  State<PurchasesPage> createState() => _PurchasesPageState();
}

class _PurchasesPageState extends State<PurchasesPage> {
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();

    // Load first batch
    Future.microtask(() {
      Provider.of<InventoryProvider>(
        context,
        listen: false,
      ).loadMorePurchases();
    });

    final provider = Provider.of<InventoryProvider>(context, listen: false);

    _scrollController.addListener(() {
      if (_scrollController.position.pixels >=
          _scrollController.position.maxScrollExtent - 200) {
        if (provider.hasMorePurchases) {
          provider.loadMorePurchases();
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final inventoryProvider = Provider.of<InventoryProvider>(context);
    final purchases = inventoryProvider.purchases;
    final _ = inventoryProvider.dealers;

    return Column(
      children: [
        // -------------------------------
        // ADD PURCHASE BUTTON
        // -------------------------------
        Padding(
          padding: const EdgeInsets.all(12),
          child: ElevatedButton.icon(
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => AddPurchaseScreen()),
              );
            },
            icon: const Icon(Icons.add, color: Colors.white),
            label: const Text(
              "Add Purchase Invoice",
              style: TextStyle(color: Colors.white),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.brand500,
              minimumSize: const Size(double.infinity, 45),
            ),
          ),
        ),

        // -------------------------------
        // PURCHASE LIST
        // -------------------------------
        Expanded(
          child: purchases.isEmpty
              ? const Center(
                  child: Text(
                    "No Purchase Invoices Found",
                    style: TextStyle(fontSize: 16),
                  ),
                )
              : ListView.builder(
                  controller: _scrollController,
                  itemCount:
                      purchases.length +
                      (inventoryProvider.hasMorePurchases ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (index == purchases.length) {
                      return const Padding(
                        padding: EdgeInsets.all(16),
                        child: Center(child: Text("No more Purchases")),
                      );
                    }

                    final purchase = purchases[index];

                    return Card(
                      margin: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      elevation: 1,
                      shape: RoundedRectangleBorder(
                        side: BorderSide(
                          color: AppColors.brand400, // Border color
                          width: 1.0, // Border thickness
                        ),
                        borderRadius: BorderRadius.circular(
                          8,
                        ), // Match your desired roundness
                      ),
                      child: ListTile(
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => ViewInvoice(
                                existingInvoice: purchase, // ✅ PASS FOR EDIT
                              ),
                            ),
                          );
                        },
                        title: Text(
                          purchase.invoiceNumber,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Divider(),
                            Text("Dealer: ${purchase.dealerName}"),
                            Text("Items: ${purchase.totalItems}"),
                            Text(
                              "Total: ₹${purchase.grandTotal.toStringAsFixed(2)}",
                            ),
                          ],
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(
                                Icons.edit,
                                color: AppColors.brand500,
                              ),
                              onPressed: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => AddPurchaseScreen(
                                      existingInvoice:
                                          purchase, // ✅ PASS FOR EDIT
                                    ),
                                  ),
                                );
                              },
                            ),
                            const SizedBox(width: 10),
                            IconButton(
                              icon: const Icon(
                                Icons.delete,
                                color: AppColors.error,
                              ),
                              onPressed: () {
                                _confirmDelete(context, purchase);
                              },
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  void _confirmDelete(BuildContext context, PurchaseInvoice purchase) {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text("Delete Purchase"),
        content: const Text("Are you sure you want to delete this invoice?"),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text("Cancel"),
          ),
          TextButton(
            onPressed: () {
              Provider.of<InventoryProvider>(
                context,
                listen: false,
              ).deletePurchase(purchase.id);
              Navigator.pop(context);
            },
            child: const Text(
              "Delete",
              style: TextStyle(color: AppColors.error),
            ),
          ),
        ],
      ),
    );
  }
}
