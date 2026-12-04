import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:tgsoft/themeData/colors.dart';
import 'package:provider/provider.dart';

import '../providers/inventory_provider.dart';
import '../models/sales.dart';

class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  double zoomLevel = 1.0;

  String get resolution {
    if (zoomLevel < 1.5) return "year";
    if (zoomLevel < 3) return "month";
    return "day";
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<InventoryProvider>();
    final summary = provider.generateSalesSummary();

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: const Text("Admin Dashboard"),
        centerTitle: true,
        flexibleSpace: AppbarWidget(),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            _buildOverviewCard(summary),

            const SizedBox(height: 20),

            _buildZoomableSalesChart(provider),

            const SizedBox(height: 20),

            _buildLowStockSection(provider),

            const SizedBox(height: 20),

            _buildTopSellingSection(provider),
          ],
        ),
      ),
    );
  }

  // ================= SALES GRAPH =================

  Widget _buildZoomableSalesChart(InventoryProvider provider) {
    final trend = provider.generateSalesTrendByResolution(resolution);

    if (trend.isEmpty) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(20),
          child: Text("No sales data available"),
        ),
      );
    }

    final spots = trend.entries.map((e) {
      return FlSpot(e.key.millisecondsSinceEpoch.toDouble(), e.value);
    }).toList()..sort((a, b) => a.x.compareTo(b.x));

    return Card(
      elevation: 4,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            const Text(
              "Sales Trend (Pinch to Zoom)",
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),

            const SizedBox(height: 20),

            GestureDetector(
              onScaleUpdate: (details) {
                setState(() {
                  zoomLevel = (zoomLevel * details.scale).clamp(1.0, 5.0);
                });
              },
              child: SizedBox(
                height: 250,
                child: LineChart(
                  LineChartData(
                    minX: spots.first.x,
                    maxX: spots.last.x,
                    minY: 0,
                    lineBarsData: [
                      LineChartBarData(
                        spots: spots,
                        isCurved: true,
                        barWidth: 3,
                      ),
                    ],
                    gridData: FlGridData(show: true),
                    borderData: FlBorderData(show: true),
                    titlesData: FlTitlesData(
                      leftTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 50, // IMPORTANT: gives space
                          interval: _calculateYInterval(spots),
                          getTitlesWidget: (value, meta) {
                            return Text(
                              _formatYAxis(value),
                              style: const TextStyle(fontSize: 10),
                            );
                          },
                        ),
                      ),
                      bottomTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          interval: _calculateInterval(spots),
                          getTitlesWidget: (value, meta) {
                            final date = DateTime.fromMillisecondsSinceEpoch(
                              value.toInt(),
                            );

                            if (resolution == "year") {
                              return Text("${date.year}");
                            } else if (resolution == "month") {
                              return Text("${date.month}/${date.year}");
                            } else {
                              return Text("${date.day}/${date.month}");
                            }
                          },
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),

            const SizedBox(height: 8),

            Text("Current View: ${resolution.toUpperCase()}"),
          ],
        ),
      ),
    );
  }

  double _calculateInterval(List<FlSpot> spots) {
    if (spots.length <= 1) return 1;

    final diff = spots.last.x - spots.first.x;

    if (diff <= 0) return 1;

    return diff / 5;
  }

  double _calculateYInterval(List<FlSpot> spots) {
    if (spots.isEmpty) return 1;

    double maxY = spots.map((e) => e.y).reduce((a, b) => a > b ? a : b);

    if (maxY <= 5) return 1;

    return (maxY / 5);
  }

  String _formatYAxis(double value) {
    if (value >= 1000000) {
      return "${(value / 1000000).toStringAsFixed(1)}M";
    } else if (value >= 1000) {
      return "${(value / 1000).toStringAsFixed(1)}K";
    } else {
      return value.toStringAsFixed(0);
    }
  }

  // ================= OVERVIEW CARD =================

  Widget _buildOverviewCard(SalesSummary summary) {
    return Card(
      elevation: 4,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              "Sales Overview",
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),

            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _buildStat("Today", summary.todaySales),
                _buildStat("Week", summary.weekSales),
              ],
            ),

            const SizedBox(height: 12),

            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _buildStat("Month", summary.monthSales),
                _buildStat("Year", summary.yearSales),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStat(String title, double amount) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(color: Colors.grey)),
        Text(
          "₹ ${amount.toStringAsFixed(2)}",
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
      ],
    );
  }

  // ================= LOW STOCK =================

  Widget _buildLowStockSection(InventoryProvider provider) {
    final lowStock = provider.lowStockProducts;

    return Card(
      elevation: 4,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              "Low Stock Alerts",
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),

            if (lowStock.isEmpty)
              const Text("No low stock items 🎉")
            else
              ...lowStock.map(
                (product) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(product.name),
                  trailing: Text(
                    "Qty: ${product.quantity}",
                    style: const TextStyle(color: AppColors.error),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  // ================= TOP SELLING =================

  Widget _buildTopSellingSection(InventoryProvider provider) {
    final topProducts = provider.getTopSellingProducts();

    return Card(
      elevation: 4,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              "Top Selling Products",
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),

            if (topProducts.isEmpty)
              const Text("No sales data available")
            else
              ...topProducts.map(
                (entry) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(entry.key!.name),
                  trailing: Text("Sold: ${entry.value}"),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
