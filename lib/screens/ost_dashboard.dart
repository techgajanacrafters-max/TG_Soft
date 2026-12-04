import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/inventory_provider.dart';
import '../services/bill_service.dart';
import 'invoice_detail_page.dart'; // LiveWhatsAppStatus
import 'package:tgsoft/themeData/colors.dart';
import 'package:tgsoft/widgets/global_loading_animation.dart';

// ─────────────────────────────────────────────────────────────────────────────
// OST Dashboard
// ─────────────────────────────────────────────────────────────────────────────
class OstDashboardPage extends StatefulWidget {
  const OstDashboardPage({super.key});

  @override
  State<OstDashboardPage> createState() => _OstDashboardPageState();
}

class _OstDashboardPageState extends State<OstDashboardPage> {
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();

    Future.microtask(() {
      final provider = context.read<InventoryProvider>();
      provider.loadMoreSales();
      provider.loadMorePurchases();
    });

    _scrollController.addListener(() {
      if (_scrollController.position.pixels >=
          _scrollController.position.maxScrollExtent - 300) {
        context.read<InventoryProvider>().loadMoreSales();
      }
    });
  }

  void _showDownloadDialog(
    BuildContext context,
    InventoryProvider provider,
    String branch,
  ) async {
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      initialDateRange: DateTimeRange(
        start: DateTime.now().subtract(const Duration(days: 30)),
        end: DateTime.now(),
      ),
    );
    if (range == null) return;

    if (!context.mounted) return;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Download Report"),
        content: const Text("Choose export format:"),
        actions: [
          TextButton.icon(
            icon: const Icon(Icons.picture_as_pdf, color: Colors.red),
            label: const Text("PDF"),
            onPressed: () async {
              Navigator.pop(ctx);
              await provider.generateBranchReport(branch: branch, range: range);
            },
          ),
          TextButton.icon(
            icon: const Icon(Icons.table_chart, color: Colors.green),
            label: const Text("Excel"),
            onPressed: () async {
              Navigator.pop(ctx);
              await provider.generateBranchExcelReport(
                branch: branch,
                range: range,
              );
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text("Excel report saved to documents folder"),
                  ),
                );
              }
            },
          ),
        ],
      ),
    );
  }

  void _showCustomerDownloadDialog(
    BuildContext context,
    InventoryProvider provider,
    String branch,
  ) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text("$branch Customer Data"),
        content: const Text("Download customer list with kids details:"),
        actions: [
          TextButton.icon(
            icon: const Icon(Icons.picture_as_pdf, color: Colors.red),
            label: const Text("PDF"),
            onPressed: () async {
              Navigator.pop(ctx);
              try {
                await provider.generateCustomerPdfReport(branch);
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(SnackBar(content: Text("Error: $e")));
                }
              }
            },
          ),
          TextButton.icon(
            icon: const Icon(Icons.table_chart, color: Colors.green),
            label: const Text("Excel"),
            onPressed: () async {
              Navigator.pop(ctx);
              try {
                await provider.generateCustomerExcelReport(branch);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        "$branch customer Excel saved to documents",
                      ),
                    ),
                  );
                }
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(SnackBar(content: Text("Error: $e")));
                }
              }
            },
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<InventoryProvider>(context);

    // OST = B2B sales only
    // final ostSales = provider.sales
    //     .where((s) => s.invoiceType == "B2B")
    //     .toList();
    final ostSales =
        provider.sales.where((s) => s.invoiceType == "B2B").toList()
          ..sort((a, b) => b.date.compareTo(a.date)); // ← add this

    final summary = provider.getOstSummary();
    double todaySales = summary["todaySales"];
    double monthSales = summary["monthSales"];
    double totalSales = summary["totalSales"];
    double totalPurchases = summary["totalPurchases"];
    double pending = summary["pending"];
    double profit = summary["profit"];

    final topDealers = provider.getTopDealers();

    return Scaffold(
      backgroundColor: Colors.grey.shade50,
      appBar: AppBar(
        title: const Text("OST Dashboard"),
        centerTitle: true,
        flexibleSpace: AppbarWidget(),
        // OST dashboard AppBar actions:
        actions: [
          IconButton(
            icon: const Icon(Icons.download),
            tooltip: "Download Report",
            onPressed: () => _showDownloadDialog(context, provider, "OST"),
          ),
          IconButton(
            icon: const Icon(Icons.people),
            tooltip: "Download Customer Data",
            onPressed: () =>
                _showCustomerDownloadDialog(context, provider, "OST"),
          ),
        ],
      ),

      body: provider.isFetchingSales && provider.sales.isEmpty
          ? const Center(child: GlobalLoadingAnimation())
          : ostSales.isEmpty
          ? const Center(child: Text("No dealer sales yet"))
          : CustomScrollView(
              controller: _scrollController,
              slivers: [
                // ── Summary Cards ──────────────────────────────────
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          "Dealer Business Overview",
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 16),
                        GridView.count(
                          crossAxisCount: 2,
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          crossAxisSpacing: 12,
                          mainAxisSpacing: 12,
                          childAspectRatio: 1.4,
                          children: [
                            _card(
                              "Today's Sales",
                              "₹${todaySales.toStringAsFixed(0)}",
                              Icons.store,
                            ),
                            _card(
                              "Monthly Sales",
                              "₹${monthSales.toStringAsFixed(0)}",
                              Icons.calendar_month,
                            ),
                            _card(
                              "Total Sales",
                              "₹${totalSales.toStringAsFixed(0)}",
                              Icons.trending_up,
                            ),
                            _card(
                              "Total Purchases",
                              "₹${totalPurchases.toStringAsFixed(0)}",
                              Icons.inventory,
                            ),
                            _card(
                              "Pending Payments",
                              "₹${pending.toStringAsFixed(0)}",
                              Icons.credit_card,
                            ),
                            _card(
                              "Est. Profit",
                              "₹${profit.toStringAsFixed(0)}",
                              Icons.paid,
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        const Divider(thickness: 3, color: Colors.red),
                        const SizedBox(height: 16),

                        // ── Top Dealers ───────────────────────────
                        if (topDealers.isNotEmpty) ...[
                          const Text(
                            "Top Dealers",
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 8),
                          ...topDealers.entries.map(
                            (entry) => ListTile(
                              dense: true,
                              leading: const Icon(
                                Icons.business,
                                color: Colors.blue,
                                size: 20,
                              ),
                              title: Text(entry.key),
                              trailing: Text(
                                "₹${entry.value.toStringAsFixed(0)}",
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          const Divider(thickness: 3, color: Colors.red),
                          const SizedBox(height: 16),
                        ],

                        // ── Invoice List header ───────────────────
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              "Dealer Invoices",
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              "${ostSales.length} invoices",
                              style: TextStyle(color: Colors.grey.shade600),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                      ],
                    ),
                  ),
                ),

                // ── Invoice List (lazy loaded) ─────────────────────
                SliverList(
                  delegate: SliverChildBuilderDelegate((context, index) {
                    if (index == ostSales.length) {
                      if (provider.hasMoreSales) {
                        return const Padding(
                          padding: EdgeInsets.all(20),
                          child: Center(child: GlobalLoadingAnimation()),
                        );
                      } else {
                        return const Padding(
                          padding: EdgeInsets.all(20),
                          child: Center(
                            child: Text(
                              "All invoices loaded",
                              style: TextStyle(color: Colors.grey),
                            ),
                          ),
                        );
                      }
                    }

                    final sale = ostSales[index];
                    return _InvoiceCard(
                      invoiceId: sale.id,
                      invoiceNumber: sale.invoiceNumber,
                      customerName: sale.customerName,
                      customerPhone: sale.customerPhone,
                      grandTotal: sale.grandTotal,
                      date: sale.date,
                      invoiceType: sale.invoiceType,
                      isB2B: true,
                    );
                  }, childCount: ostSales.length + 1),
                ),
              ],
            ),
    );
  }

  Widget _card(String title, String value, IconData icon) {
    return Card(
      elevation: 3,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Colors.pinkAccent),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 26, color: Colors.red),
            const SizedBox(height: 8),
            Text(
              value,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Shared Invoice Card — used in both dashboard lists
// Shows customer info, amount, date, and live WhatsApp delivery status
// ─────────────────────────────────────────────────────────────────────────────
class _InvoiceCard extends StatelessWidget {
  final String invoiceId;
  final String invoiceNumber;
  final String customerName;
  final String customerPhone;
  final double grandTotal;
  final DateTime date;
  final String invoiceType;
  final bool isB2B;

  const _InvoiceCard({
    required this.invoiceId,
    required this.invoiceNumber,
    required this.customerName,
    required this.customerPhone,
    required this.grandTotal,
    required this.date,
    required this.invoiceType,
    this.isB2B = false,
  });

  @override
  Widget build(BuildContext context) {
    final dateStr =
        "${date.day.toString().padLeft(2, '0')}/"
        "${date.month.toString().padLeft(2, '0')}/"
        "${date.year}";

    return InkWell(
      onTap: () async {
        // Navigate to detail page
        final result = await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => InvoiceDetailPage(
              invoiceId: invoiceId,
              invoiceType: invoiceType,
            ),
          ),
        );

        // If invoice was deleted, refresh the list
        if (result == true && context.mounted) {
          // Refresh the provider data
          final provider = context.read<InventoryProvider>();
          provider.loadMoreSales(reset: true);
        }
      },
      child: Card(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        elevation: 2,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: isB2B ? Colors.blue.shade100 : Colors.red.shade100,
            width: 1,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ── Top row: invoice number + amount ────────────
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  // Invoice number badge
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: isB2B ? Colors.blue.shade50 : Colors.red.shade50,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      invoiceNumber,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: isB2B ? Colors.blue : Colors.red,
                      ),
                    ),
                  ),
                  // Amount
                  Text(
                    "₹${grandTotal.toStringAsFixed(0)}",
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Colors.green,
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 8),

              // ── Customer name + phone ────────────────────────
              Row(
                children: [
                  Icon(
                    isB2B ? Icons.business : Icons.person,
                    size: 16,
                    color: Colors.grey,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      customerName,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 4),

              Row(
                children: [
                  const Icon(Icons.phone, size: 14, color: Colors.grey),
                  const SizedBox(width: 6),
                  Text(
                    customerPhone,
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                  const Spacer(),
                  const Icon(
                    Icons.calendar_today,
                    size: 13,
                    color: Colors.grey,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    dateStr,
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ],
              ),

              const SizedBox(height: 8),
              const Divider(height: 1),
              const SizedBox(height: 8),

              // ── WhatsApp delivery status (live from Firestore) ──
              Row(
                children: [
                  const Icon(
                    Icons.message_rounded,
                    size: 16,
                    color: Colors.green,
                  ),
                  const SizedBox(width: 6),
                  const Text(
                    "WhatsApp: ",
                    style: TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                  LiveWhatsAppStatus(invoiceId: invoiceId),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// class _InvoiceCard extends StatelessWidget {
//   final String invoiceId;
//   final String invoiceNumber;
//   final String customerName;
//   final String customerPhone;
//   final double grandTotal;
//   final DateTime date;
//   final String invoiceType;
//   final bool isB2B;
//
//   const _InvoiceCard({
//     required this.invoiceId,
//     required this.invoiceNumber,
//     required this.customerName,
//     required this.customerPhone,
//     required this.grandTotal,
//     required this.date,
//     required this.invoiceType,
//     this.isB2B = false,
//   });
//
//   @override
//   Widget build(BuildContext context) {
//     final dateStr =
//         "${date.day.toString().padLeft(2, '0')}/"
//         "${date.month.toString().padLeft(2, '0')}/"
//         "${date.year}";
//
//     return Card(
//       margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
//       elevation: 2,
//       shape: RoundedRectangleBorder(
//         borderRadius: BorderRadius.circular(12),
//         side: BorderSide(
//           color: isB2B ? Colors.blue.shade100 : Colors.red.shade100,
//           width: 1,
//         ),
//       ),
//       child: Padding(
//         padding: const EdgeInsets.all(12),
//         child: Column(
//           crossAxisAlignment: CrossAxisAlignment.start,
//           children: [
//             // ── Top row: invoice number + amount ────────────
//             Row(
//               mainAxisAlignment: MainAxisAlignment.spaceBetween,
//               children: [
//                 // Invoice number badge
//                 Container(
//                   padding:
//                   const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
//                   decoration: BoxDecoration(
//                     color: isB2B
//                         ? Colors.blue.shade50
//                         : Colors.red.shade50,
//                     borderRadius: BorderRadius.circular(6),
//                   ),
//                   child: Text(
//                     invoiceNumber,
//                     style: TextStyle(
//                       fontSize: 12,
//                       fontWeight: FontWeight.bold,
//                       color: isB2B ? Colors.blue : Colors.red,
//                     ),
//                   ),
//                 ),
//                 // Amount
//                 Text(
//                   "₹${grandTotal.toStringAsFixed(0)}",
//                   style: const TextStyle(
//                     fontSize: 16,
//                     fontWeight: FontWeight.bold,
//                     color: Colors.green,
//                   ),
//                 ),
//               ],
//             ),
//
//             const SizedBox(height: 8),
//
//             // ── Customer name + phone ────────────────────────
//             Row(
//               children: [
//                 Icon(
//                   isB2B ? Icons.business : Icons.person,
//                   size: 16,
//                   color: Colors.grey,
//                 ),
//                 const SizedBox(width: 6),
//                 Expanded(
//                   child: Text(
//                     customerName,
//                     style: const TextStyle(
//                       fontSize: 14,
//                       fontWeight: FontWeight.w600,
//                     ),
//                     overflow: TextOverflow.ellipsis,
//                   ),
//                 ),
//               ],
//             ),
//
//             const SizedBox(height: 4),
//
//             Row(
//               children: [
//                 const Icon(Icons.phone, size: 14, color: Colors.grey),
//                 const SizedBox(width: 6),
//                 Text(
//                   customerPhone,
//                   style: const TextStyle(fontSize: 12, color: Colors.grey),
//                 ),
//                 const Spacer(),
//                 const Icon(Icons.calendar_today,
//                     size: 13, color: Colors.grey),
//                 const SizedBox(width: 4),
//                 Text(
//                   dateStr,
//                   style: const TextStyle(fontSize: 12, color: Colors.grey),
//                 ),
//               ],
//             ),
//
//             const SizedBox(height: 8),
//             const Divider(height: 1),
//             const SizedBox(height: 8),
//
//             // ── WhatsApp delivery status (live from Firestore) ──
//             Row(
//               children: [
//                 const Icon(Icons.message_rounded, size: 16, color: Colors.green),
//                 const SizedBox(width: 6),
//                 const Text(
//                   "WhatsApp: ",
//                   style: TextStyle(fontSize: 12, color: Colors.grey),
//                 ),
//                 // This rebuilds automatically when Firestore updates
//                 LiveWhatsAppStatus(invoiceId: invoiceId),
//               ],
//             ),
//           ],
//         ),
//       ),
//     );
//   }
// }
