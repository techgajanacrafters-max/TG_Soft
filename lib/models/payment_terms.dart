import 'package:hive/hive.dart';
import 'package:tgsoft/models/payment_type.dart';

part 'payment_terms.g.dart';

@HiveType(typeId: 2)
class PaymentTerms extends HiveObject {
  @HiveField(0)
  PaymentType type;

  @HiveField(1)
  int creditDays;

  @HiveField(2)
  double downPayment;

  @HiveField(3)
  List<DateTime> emiDates;

  @HiveField(4)
  double emiAmount;

  PaymentTerms({
    required this.type,
    this.creditDays = 0,
    this.downPayment = 0,
    this.emiDates = const [],
    this.emiAmount = 0,
  });

  // ---------------------------
  // Factory Constructors
  // ---------------------------

  factory PaymentTerms.cash() {
    return PaymentTerms(type: PaymentType.cash);
  }

  factory PaymentTerms.credit({int days = 30}) {
    return PaymentTerms(type: PaymentType.credit, creditDays: days);
  }

  factory PaymentTerms.emi({
    double downPayment = 0,
    double emiAmount = 0,
    List<DateTime> emiDates = const [],
  }) {
    return PaymentTerms(
      type: PaymentType.emi,
      downPayment: downPayment,
      emiAmount: emiAmount,
      emiDates: emiDates,
    );
  }

  // ---------------------------
  // JSON Support
  // ---------------------------

  factory PaymentTerms.fromJson(Map<String, dynamic> json) => PaymentTerms(
    type: PaymentType.values[json['type']],
    creditDays: json['creditDays'] ?? 0,
    downPayment: (json['downPayment'] ?? 0).toDouble(),
    emiDates: (json['emiDates'] as List? ?? [])
        .map((e) => DateTime.parse(e))
        .toList(),
    emiAmount: (json['emiAmount'] ?? 0).toDouble(),
  );

  Map<String, dynamic> toJson() => {
    'type': type.index,
    'creditDays': creditDays,
    'downPayment': downPayment,
    'emiDates': emiDates.map((e) => e.toIso8601String()).toList(),
    'emiAmount': emiAmount,
  };

  // ---------------------------
  // Helpers
  // ---------------------------

  String get description {
    switch (type) {
      case PaymentType.cash:
        return 'Cash Payment';
      case PaymentType.credit:
        return 'Credit: $creditDays days';
      case PaymentType.emi:
        return 'EMI: ${emiDates.length} installments';
    }
  }

  bool get isCredit => type == PaymentType.credit;
  bool get isEmi => type == PaymentType.emi;
  bool get isCash => type == PaymentType.cash;
}
