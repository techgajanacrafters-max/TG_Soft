import 'package:hive/hive.dart';
import 'package:tgsoft/models/bill_type.dart';

import 'invoice_item.dart';
import 'payment_mode.dart';

part 'sales_invoice.g.dart';

@HiveType(typeId: 10)
class SalesInvoice extends HiveObject {
  @HiveField(0)
  String id;

  @HiveField(1)
  String invoiceNumber;

  @HiveField(2)
  String customerName;

  @HiveField(3)
  String customerPhone;

  @HiveField(4)
  DateTime date;

  @HiveField(5)
  DateTime? deliveryDate;

  @HiveField(6)
  List<InvoiceItem> items;

  @HiveField(7)
  double discount; // Invoice level discount

  @HiveField(8)
  double gst; // GST percentage

  @HiveField(9)
  PaymentMode paymentMode;

  @HiveField(10)
  String? customerAddress;

  @HiveField(11)
  String? customerEmail;

  @HiveField(12)
  String? salesPerson;

  @HiveField(13)
  String? notes;

  @HiveField(14)
  String invoiceType;

  @HiveField(15)
  BillType? billType;

  @HiveField(16)
  double grandTotal;

  @HiveField(17)
  int totalItems;

  @HiveField(18)
  String? kidsName;

  @HiveField(19)
  DateTime? kidsDob;

  @HiveField(20)
  String? shopId;

  @HiveField(21)
  String? employeeId;

  @HiveField(22)
  String? employeeName;

  SalesInvoice({
    required this.id,
    required this.invoiceNumber,
    required this.customerName,
    required this.customerPhone,
    required this.date,
    required this.items,
    required this.paymentMode,
    this.deliveryDate,
    this.customerAddress,
    this.customerEmail,
    this.salesPerson,
    this.notes,
    this.discount = 0.0,
    this.gst = 0.0,
    this.invoiceType = 'Sale',
    required this.billType,
    required this.grandTotal,
    this.totalItems = 0,
    this.kidsName,
    this.kidsDob,
    this.shopId,
    this.employeeId,
    this.employeeName,
  });

  // --------------------------------------------------
  // PRIVATE ROUNDING HELPER (IMPORTANT FOR BILLING)
  // --------------------------------------------------

  double _round(double value) => double.parse(value.toStringAsFixed(2));

  // --------------------------------------------------
  // BUSINESS LOGIC
  // --------------------------------------------------

  /// Total before discount & GST
  double get subtotal => _round(
    items.fold(0.0, (sum, item) => sum + (item.sellingPrice * item.quantity)),
  );

  /// Item discounts + invoice discount
  double get totalDiscount =>
      _round(discount + items.fold(0.0, (sum, item) => sum + item.discount));

  /// GST amount calculated after discount
  double get totalGst => _round((subtotal - totalDiscount) * (gst / 100));

  /// Final payable amount
  double get grandTotal1 => _round(subtotal - totalDiscount + totalGst);

  /// Total quantity sold
  // int get totalItems =>
  //     items.fold(0, (sum, item) => sum + item.quantity);

  /// Credit invoice checker
  bool get isCredit => paymentMode == PaymentMode.credit;

  // --------------------------------------------------
  // JSON SUPPORT (For API / Export)
  // --------------------------------------------------

  factory SalesInvoice.fromJson(
    Map<String, dynamic> json,
    String id,
  ) => SalesInvoice(
    id: id,
    invoiceNumber: json['invoiceNumber'],
    customerName: json['customerName'],
    customerPhone: json['customerPhone'],
    date: DateTime.parse(json['date']),
    deliveryDate: json['deliveryDate'] != null
        ? DateTime.parse(json['deliveryDate'])
        : null,
    items: (json['items'] as List).map((e) => InvoiceItem.fromJson(e)).toList(),
    discount: (json['discount'] ?? 0).toDouble(),
    gst: (json['gst'] ?? 0).toDouble(),
    paymentMode: PaymentMode.values[json['paymentMode']],
    customerAddress: json['customerAddress'],
    customerEmail: json['customerEmail'],
    salesPerson: json['salesPerson'],
    notes: json['notes'],
    invoiceType: json['invoiceType'] ?? 'Sale',
    billType: json['billType'],
    grandTotal: (json['grandTotal'] ?? 0).toDouble(),
    totalItems: json['totalItems'] ?? 0,
    kidsName: json['kidsName'],
    kidsDob: json['kidsDob'] != null ? DateTime.parse(json['kidsDob']) : null,
    shopId:
        json['shopId'] as String? ??
        json['ownerId'] as String? ??
        json['userId'] as String?,
    employeeId: json['employeeId'] as String?,
    employeeName: json['employeeName'] as String?,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'invoiceNumber': invoiceNumber,
    'customerName': customerName,
    'customerPhone': customerPhone,
    'date': date.toIso8601String(),
    'deliveryDate': deliveryDate?.toIso8601String(),
    'items': items.map((e) => e.toJson()).toList(),
    'discount': discount,
    'gst': gst,
    'paymentMode': paymentMode.index,
    'customerAddress': customerAddress,
    'customerEmail': customerEmail,
    'salesPerson': salesPerson,
    'notes': notes,
    'invoiceType': invoiceType,
    'billType': billType,
    'grandTotal': grandTotal,
    'totalItems': totalItems,
    'kidsName': kidsName,
    'kidsDob': kidsDob?.toIso8601String(),
    if (shopId != null) 'shopId': shopId,
    'employeeId': employeeId,
    'employeeName': employeeName,
  };

  SalesInvoice copyWithKidsInfo({String? kidsName, DateTime? kidsDob}) {
    return SalesInvoice(
      id: id,
      invoiceNumber: invoiceNumber,
      customerName: customerName,
      customerPhone: customerPhone,
      date: date,
      items: items,
      paymentMode: paymentMode,
      deliveryDate: deliveryDate,
      customerAddress: customerAddress,
      customerEmail: customerEmail,
      salesPerson: salesPerson,
      notes: notes,
      discount: discount,
      gst: gst,
      invoiceType: invoiceType,
      billType: billType,
      grandTotal: grandTotal,
      totalItems: totalItems,
      kidsName: kidsName ?? this.kidsName,
      kidsDob: kidsDob ?? this.kidsDob,
      shopId: shopId,
      employeeId: employeeId,
      employeeName: employeeName,
    );
  }
}
