import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:hive/hive.dart';
import 'package:tgsoft/models/payment_terms.dart';

import 'dealer.dart';
import 'purchase_item.dart';
import 'payment_record.dart';

part 'purchase_invoice.g.dart';

@HiveType(typeId: 8)
class PurchaseInvoice extends HiveObject {
  @HiveField(0)
  String id;

  @HiveField(1)
  String invoiceNumber;

  @HiveField(2)
  DateTime invoiceDate;

  @HiveField(3)
  String dealerId;

  @HiveField(4)
  List<PurchaseItem> items;

  @HiveField(5)
  double subtotal;

  @HiveField(6)
  double gstAmount;

  @HiveField(7)
  double total;

  @HiveField(8)
  bool isGst;

  @HiveField(9)
  PaymentTerms paymentTerms;

  @HiveField(10)
  List<PaymentRecord> payments;

  @HiveField(11)
  DateTime createdAt;

  @HiveField(12)
  String? remarks;

  @HiveField(13)
  String? dealerName; // Optional: store dealer name for UI convenience

  @HiveField(14)
  String? shopId;

  PurchaseInvoice({
    required this.id,
    required this.invoiceNumber,
    required this.invoiceDate,
    required this.dealerId,
    required this.items,
    required this.subtotal,
    required this.gstAmount,
    required this.total,
    required this.isGst,
    required this.paymentTerms,
    this.payments = const [],
    DateTime? createdAt,
    this.remarks,
    this.dealerName,
    this.shopId,
  }) : createdAt = createdAt ?? DateTime.now();

  // ------------------------
  // JSON Support
  // ------------------------
  factory PurchaseInvoice.fromJson(Map<String, dynamic> json) =>
      PurchaseInvoice(
        id: json['id'] ?? '',
        invoiceNumber: json['invoiceNumber'] ?? '',
        invoiceDate: json['invoiceDate'] == null
            ? DateTime.now()
            : json['invoiceDate'] is String
            ? DateTime.parse(json['invoiceDate'])
            : (json['invoiceDate'] as Timestamp).toDate(),
        dealerId: json['dealerId'] ?? '',
        dealerName: json['dealerName']?.toString() ?? '', // optional
        items: (json['items'] as List? ?? [])
            .map((e) => PurchaseItem.fromJson(e))
            .toList(),
        subtotal: (json['subtotal'] ?? 0).toDouble(),
        gstAmount: (json['gstAmount'] ?? 0).toDouble(),
        total: (json['total'] ?? 0).toDouble(),
        isGst: json['isGst'] ?? false,
        paymentTerms: json['paymentTerms'] != null
            ? PaymentTerms.fromJson(json['paymentTerms'])
            : PaymentTerms.cash(),
        payments: (json['payments'] as List? ?? [])
            .map((e) => PaymentRecord.fromJson(e))
            .toList(),
        createdAt: json['createdAt'] == null
            ? DateTime.now()
            : json['createdAt'] is String
            ? DateTime.parse(json['createdAt'])
            : (json['createdAt'] as Timestamp).toDate(),
        remarks: json['remarks'],
        shopId: json['shopId'] as String?,
      );

  Map<String, dynamic> toJson() => {
    'id': id,
    'invoiceNumber': invoiceNumber,
    'invoiceDate': invoiceDate.toIso8601String(),
    'dealerId': dealerId,
    'dealerName': dealerName,
    'items': items.map((e) => e.toJson()).toList(),
    'subtotal': subtotal,
    'gstAmount': gstAmount,
    'total': total,
    'isGst': isGst,
    'paymentTerms': paymentTerms.toJson(),
    'payments': payments.map((e) => e.toJson()).toList(),
    'createdAt': createdAt.toIso8601String(),
    'remarks': remarks,
    if (shopId != null) 'shopId': shopId,
  };

  // ------------------------
  // Business Logic
  // ------------------------
  double get paidAmount =>
      payments.fold(0, (sum, payment) => sum + payment.amount);

  double get pendingAmount => total - paidAmount;

  bool get isFullyPaid => pendingAmount <= 0;

  // ------------------------
  // Computed Getters for UI
  // ------------------------
  int get totalItems => items.fold(0, (sum, item) => sum + item.quantity);

  double get grandTotal =>
      subtotal - 0 + gstAmount; // you can adjust if discount added

  String get displayDealerName =>
      dealerName?.isNotEmpty == true ? dealerName! : "Unknown Dealer";

  // To get dealer name, you can pass the dealer list from provider
  String dealerNameFrom(List<Dealer> dealers) {
    final dealer = dealers.firstWhere(
      (d) => d.id == dealerId,
      orElse: () => Dealer(
        id: dealerId,
        name: "Unknown",
        phone: '',
        email: '',
        address: '',
        gstin: '',
        paymentTerms: PaymentTerms.cash(),
      ),
    );
    return dealer.name;
  }
}
