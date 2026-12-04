import 'package:tgsoft/models/bill_type.dart';
import 'package:tgsoft/models/product.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'invoice_item.dart';

// class InvoiceItem {
//   final String productId;
//   String productName;
//   final Product? product;
//   final double sellingPrice;
//   int quantity;
//   double discount;
//
//
//   InvoiceItem({
//     required this.productId,
//     required this.productName,
//     this.product,
//     required this.sellingPrice,
//     required this.quantity,
//     this.discount = 0.0,
//   });

// double get total => (sellingPrice * quantity) - discount;

//   factory InvoiceItem.fromJson(Map<String, dynamic> json) =>
//       InvoiceItem(
//           productId: json['productId'],
//           productName: json['productName'],
//           sellingPrice: (json['sellingPrice'] ?? 0).toDouble(),
//           quantity: json['quantity'] ?? 0,
//           discount: (json['discount'] ?? 0).toDouble(),
//       );
//
//   Map<String, dynamic> toJson() => {
//     'productId': productId,
//     'productName': productName,
//     'sellingPrice': sellingPrice,
//     'quantity': quantity,
//     'discount': discount,
//   };
// }

class Invoice {
  final String id;
  final String? shopId;

  final String customerName;

  final String customerPhone;

  final DateTime date;

  final DateTime? deliveryDate;

  final List<InvoiceItem> items;

  final double discount;
  final double gst;
  final String paymentMethod;

  final String? customerAddress;
  final String? customerEmail;
  final String? salesPerson;
  final String? employeeId;
  final String? employeeName;
  final String? notes;

  final String invoiceType;
  final BillType? billType;
  final String invoiceNumber;

  final String? gstNumber;
  final String? panNumber;

  final String? orderNumber;
  final String? dcNumber;
  final String? lrNumber;
  final String? vehicleNumber;

  final String? totalBoxes;
  final String? transport;
  final DateTime? orderDate;
  final DateTime? dcDate;
  final DateTime? dueDate;
  final DateTime? lrDate;

  // B2C specific
  final String? kidsName;
  final DateTime? kidsDob;
  final String? type; // "Sales" or "Service"

  // B2B specific
  final String? selectedBankId;

  Invoice({
    required this.id,
    required this.customerName,
    required this.customerPhone,
    required this.date,
    required this.items,
    required this.invoiceNumber,

    this.shopId,
    this.deliveryDate,
    this.customerAddress,
    this.customerEmail,
    this.salesPerson,
    this.employeeId,
    this.employeeName,
    this.notes,

    this.discount = 0.0,
    this.gst = 0.0,
    this.paymentMethod = 'Cash',
    this.invoiceType = 'Sale',
    this.billType,
    this.gstNumber = '',
    this.panNumber = '',
    this.orderNumber = '',
    this.dcNumber = '',
    this.lrNumber = '',
    this.vehicleNumber = '',
    this.totalBoxes = '',
    this.transport = '',
    this.orderDate,
    this.dcDate,
    this.dueDate,
    this.lrDate,
    this.kidsName,
    this.kidsDob,
    this.type,
    this.selectedBankId,
  });

  double get acttotal {
    return items.fold(
      0.0,
      (sum, item) => sum + (item.sellingPrice * item.quantity),
    );
  }

  double get totalDiscount {
    return items.fold(discount, (sum, item) => sum + item.discount);
  }

  double get subtotal {
    return acttotal - totalDiscount;
  }

  double get totalGst {
    return subtotal * (gst / 100);
  }

  double get grandTotal {
    return subtotal + totalGst;
  }

  int get totalItems {
    return items.fold(0, (sum, item) => sum + item.quantity);
  }

  factory Invoice.fromJson(Map<String, dynamic> json) {
    return Invoice(
      id: json['id'],
      shopId: json['shopId'] as String? ?? json['ownerId'] as String?,
      customerName: json['customerName'],
      customerPhone: json['customerPhone'],
      date: DateTime.parse(json['date']),
      deliveryDate: json['deliveryDate'] != null
          ? DateTime.parse(json['deliveryDate'])
          : null,

      items: List<InvoiceItem>.from(
        json['items'].map(
          (x) => InvoiceItem(
            product: Product.fromJson(x['product']),
            productId: x['productId'],
            productName: x['productName'],
            sellingPrice: (x['sellingPrice'] ?? 0).toDouble(),
            quantity: x['quantity'],
            discount: (x['discount'] ?? 0).toDouble(),
          ),
        ),
      ),

      discount: (json['discount'] ?? 0).toDouble(),
      gst: (json['gst'] ?? 0).toDouble(),
      paymentMethod: json['paymentMethod'] ?? 'Cash',

      customerAddress: json['customerAddress'],
      customerEmail: json['customerEmail'],
      salesPerson: json['salesPerson'],
      employeeId: json['employeeId'],
      employeeName: json['employeeName'],
      notes: json['notes'],

      invoiceNumber: json['invoiceNumber'],
      invoiceType: json['invoiceType'] ?? 'Sale',
      billType: json['billType'],
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      if (shopId != null) 'shopId': shopId,
      'customerName': customerName,
      'customerPhone': customerPhone,
      'date': date.toIso8601String(),
      'deliveryDate': deliveryDate?.toIso8601String(),

      'items': items.map((item) {
        return {
          'product': item.product.toJson(),
          'quantity': item.quantity,
          'discount': item.discount,
        };
      }).toList(),

      'discount': discount,
      'gst': gst,
      'paymentMethod': paymentMethod,

      'customerAddress': customerAddress,
      'customerEmail': customerEmail,
      'salesPerson': salesPerson,
      'employeeId': employeeId,
      'employeeName': employeeName,
      'notes': notes,

      'invoiceNumber': invoiceNumber,
      'invoiceType': invoiceType,
      'billType': billType,
    };
  }
}

// Helper class to manage invoice numbers
class InvoiceNumberManager {
  static const String _lastInvoiceNumberKey = 'last_invoice_number';

  // Generate a new invoice number
  static Future<String> generateInvoiceNumber() async {
    final prefs = await SharedPreferences.getInstance();

    final now = DateTime.now();

    int startYear = now.month >= 4
        ? now.year
        : now.year - 1; // Financial year starts April
    int endYear = startYear + 1;

    String financialYear =
        "${startYear.toString()}-${endYear.toString().substring(2)}";

    String key = 'invoice_$financialYear';

    int lastNumber = prefs.getInt(key) ?? 0;
    int newNumber = lastNumber + 1;

    await prefs.setInt(key, newNumber);

    return "$financialYear/${newNumber.toString().padLeft(5, '0')}";
  }

  // Get the last invoice number without incrementing
  static Future<String> getLastInvoiceNumber() async {
    final prefs = await SharedPreferences.getInstance();
    int lastNumber = prefs.getInt(_lastInvoiceNumberKey) ?? 0;
    return 'INV-${DateTime.now().year}-${lastNumber.toString().padLeft(5, '0')}';
  }

  // Reset invoice number (optional)
  static Future<void> resetInvoiceNumber() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_lastInvoiceNumberKey);
  }

  // Set a specific invoice number (useful for importing/restoring)
  static Future<void> setInvoiceNumber(int number) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_lastInvoiceNumberKey, number);
  }
}
