import 'package:flutter/material.dart';
import 'package:tgsoft/themeData/colors.dart';
import 'package:provider/provider.dart';

import '../providers/inventory_provider.dart';
import 'add_dealer_screen.dart';

class DealersPage extends StatefulWidget {
  const DealersPage({super.key});

  @override
  State<DealersPage> createState() => _DealersPageState();
}

class _DealersPageState extends State<DealersPage> {
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();

    // first load
    Future.microtask(() {
      Provider.of<InventoryProvider>(context, listen: false).loadMoreDealers();
    });

    _scrollController.addListener(() {
      if (_scrollController.position.pixels >=
          _scrollController.position.maxScrollExtent - 200) {
        Provider.of<InventoryProvider>(
          context,
          listen: false,
        ).loadMoreDealers();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<InventoryProvider>(
      builder: (context, provider, _) {
        final dealers = provider.dealers;

        return Column(
          children: [
            // ---------------- ADD BUTTON ----------------
            Padding(
              padding: const EdgeInsets.all(12),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.brand500,
                  ),
                  icon: const Icon(Icons.add, color: Colors.white),
                  label: const Text(
                    "Add Dealer",
                    style: TextStyle(color: Colors.white),
                  ),
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const AddDealerScreen(),
                      ),
                    );
                  },
                ),
              ),
            ),

            // ---------------- DEALER LIST ----------------
            Expanded(
              child: dealers.isEmpty
                  ? const Center(
                      child: Text(
                        "No Dealers Added",
                        style: TextStyle(fontSize: 16),
                      ),
                    )
                  : ListView.builder(
                      controller: _scrollController,
                      itemCount: provider.hasMoreDealers
                          ? dealers.length + 1
                          : dealers.length,
                      itemBuilder: (context, index) {
                        if (index == dealers.length) {
                          return const Padding(
                            padding: EdgeInsets.all(16),
                            child: Center(child: Text("No more dealers")),
                          );
                        }

                        final dealer = dealers[index];

                        return Card(
                          shape: RoundedRectangleBorder(
                            side: BorderSide(
                              color: AppColors.brand400, // Border color
                              width: 1.0, // Border thickness
                            ),
                            borderRadius: BorderRadius.circular(
                              8,
                            ), // Match your desired roundness
                          ),
                          elevation: 1,
                          margin: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          child: ListTile(
                            title: Text(
                              dealer.name,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Divider(),
                                Text("Phone: ${dealer.phone}"),
                                if (dealer.gstin.isNotEmpty)
                                  Text("GST: ${dealer.gstin}"),
                                Text("PAN: ${dealer.pan}"),
                              ],
                            ),

                            // ---------------- ACTIONS ----------------
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                // EDIT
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
                                            AddDealerScreen(dealer: dealer),
                                      ),
                                    );
                                  },
                                ),

                                // DELETE
                                IconButton(
                                  icon: const Icon(
                                    Icons.delete,
                                    color: AppColors.error,
                                  ),
                                  onPressed: () {
                                    _confirmDelete(
                                      context,
                                      provider,
                                      dealer.id,
                                    );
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
      },
    );
  }

  void _confirmDelete(
    BuildContext context,
    InventoryProvider provider,
    String dealerId,
  ) {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text("Delete Dealer"),
        content: const Text("Are you sure you want to delete this dealer?"),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text("Cancel"),
          ),
          ElevatedButton(
            onPressed: () {
              provider.deleteDealer(dealerId);
              Navigator.pop(context);
            },
            child: const Text("Delete"),
          ),
        ],
      ),
    );
  }
}
