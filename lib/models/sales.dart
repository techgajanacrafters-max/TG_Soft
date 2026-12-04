import 'package:tgsoft/models/product.dart';

class SalesData {
  final DateTime date;
  final double amount;
  final int itemsSold;

  SalesData({
    required this.date,
    required this.amount,
    required this.itemsSold,
  });

  SalesData.fromInts({
    required this.date,
    required int amount,
    required this.itemsSold,
  }) : amount = amount.toDouble();
}

class SalesSummary {
  final double todaySales;
  final double weekSales;
  final double monthSales;
  final double yearSales;

  final int todayItems;
  final int weekItems;
  final int monthItems;
  final int yearItems;

  final List<MapEntry<Product?, int>> topSellingProducts;

  SalesSummary({
    required this.todaySales,
    required this.weekSales,
    required this.monthSales,
    required this.yearSales,
    required this.todayItems,
    required this.weekItems,
    required this.monthItems,
    required this.yearItems,
    required this.topSellingProducts,
  });
}
