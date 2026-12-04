import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:fl_chart/fl_chart.dart';

import '../providers/inventory_provider.dart';
import '../themeData/colors.dart';

class ReportsPage extends StatefulWidget {
  const ReportsPage({super.key});

  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  DateTimeRange? selectedRange;

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<InventoryProvider>();

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: const Text("Financial Reports"),
        centerTitle: true,
        flexibleSpace: AppbarWidget(),
      ),
      body: Column(
        children: [
          const SizedBox(height: 15),

          /// 🔹 Date Range Button
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.brand500,
            ),
            icon: const Icon(Icons.date_range, color: Colors.white),
            label: const Text(
              "Select Date Range",
              style: TextStyle(color: Colors.white),
            ),
            onPressed: () async {
              final range = await showDateRangePicker(
                context: context,
                firstDate: DateTime(2020),
                lastDate: DateTime.now(),
              );

              if (!context.mounted) return;

              if (range != null) {
                setState(() => selectedRange = range);
              }
            },
          ),

          const SizedBox(height: 10),

          /// 🔹 Export Buttons
          if (selectedRange != null)
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.brand400,
                  ),
                  icon: const Icon(Icons.picture_as_pdf, color: Colors.white),
                  label: const Text(
                    "Export PDF",
                    style: TextStyle(color: Colors.white),
                  ),
                  onPressed: () async {
                    await provider.generatePdfReport(selectedRange!);
                    _showSnack("PDF generated successfully");
                  },
                ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.brand500,
                  ),
                  icon: const Icon(Icons.table_chart, color: Colors.white),
                  label: const Text(
                    "Export Excel",
                    style: TextStyle(color: Colors.white),
                  ),
                  onPressed: () async {
                    await provider.generateExcelReport(selectedRange!);
                    _showSnack("Excel generated successfully");
                  },
                ),
              ],
            ),

          const SizedBox(height: 15),

          Expanded(
            child: selectedRange == null
                ? const Center(
                    child: Text(
                      "Select a date range to view reports",
                      style: TextStyle(fontSize: 16),
                    ),
                  )
                : _buildFinancialReport(provider, selectedRange!),
          ),
        ],
      ),
    );
  }

  Widget _buildFinancialReport(
    InventoryProvider provider,
    DateTimeRange range,
  ) {
    final trend = provider.generateFinancialTrend(range);
    final salesList = provider.getSalesByDateRange(range);

    if (trend.isEmpty && salesList.isEmpty) {
      return const Center(child: Text("No transactions in this range"));
    }

    final sortedEntries = trend.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));

    double totalSales = 0;
    double totalPurchase = 0;

    List<FlSpot> salesSpots = [];
    List<FlSpot> purchaseSpots = [];

    for (int i = 0; i < sortedEntries.length; i++) {
      final sales = sortedEntries[i].value["sales"] ?? 0;
      final purchase = sortedEntries[i].value["purchase"] ?? 0;

      totalSales += sales;
      totalPurchase += purchase;

      salesSpots.add(FlSpot(i.toDouble(), sales));
      purchaseSpots.add(FlSpot(i.toDouble(), purchase));
    }

    final profit = totalSales - totalPurchase;

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          /// 🔹 SUMMARY
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _summaryCard("Sales", totalSales, AppColors.brand600),
              _summaryCard("Purchase", totalPurchase, AppColors.brand400),
              _summaryCard(
                "Profit",
                profit,
                profit >= 0 ? AppColors.success : AppColors.error,
              ),
            ],
          ),

          const SizedBox(height: 20),

          /// 🔹 CHART
          SizedBox(
            height: 200,
            child: LineChart(
              LineChartData(
                borderData: FlBorderData(show: true),
                gridData: FlGridData(show: true),
                titlesData: const FlTitlesData(show: false),
                lineBarsData: [
                  LineChartBarData(
                    spots: salesSpots,
                    isCurved: true,
                    barWidth: 3,
                    color: AppColors.brand600,
                    dotData: FlDotData(show: false),
                  ),
                  LineChartBarData(
                    spots: purchaseSpots,
                    isCurved: true,
                    barWidth: 3,
                    color: AppColors.brand400,
                    dotData: FlDotData(show: false),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 25),

          /// 🔹 SALES INVOICE TITLE
          const Align(
            alignment: Alignment.centerLeft,
            child: Text(
              "Sales Invoices",
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ),

          const SizedBox(height: 10),

          /// 🔹 SALES LIST
          Expanded(
            child: salesList.isEmpty
                ? const Center(child: Text("No Sales Invoices"))
                : ListView.builder(
                    itemCount: salesList.length,
                    itemBuilder: (context, index) {
                      final sale = salesList[index];

                      return Card(
                        margin: const EdgeInsets.symmetric(vertical: 5),
                        child: ListTile(
                          title: Text(
                            sale.invoiceNumber,
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text("Customer: ${sale.customerName}"),
                              Text("Items: ${sale.totalItems}"),
                              Text(
                                "Total: ₹${sale.grandTotal.toStringAsFixed(2)}",
                              ),
                            ],
                          ),
                          trailing: Text(
                            "${sale.date.day}/${sale.date.month}/${sale.date.year}",
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _summaryCard(String title, double value, Color color) {
    return Expanded(
      child: Card(
        elevation: 4,
        margin: const EdgeInsets.symmetric(horizontal: 6),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: [
              Text(
                title,
                style: TextStyle(fontWeight: FontWeight.bold, color: color),
              ),
              const SizedBox(height: 8),
              Text(
                "₹${value.toStringAsFixed(2)}",
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showSnack(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}
