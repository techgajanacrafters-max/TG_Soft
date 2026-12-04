import 'package:hive/hive.dart';

import 'payment_mode.dart';

part 'payment_record.g.dart';

@HiveType(typeId: 6)
class PaymentRecord extends HiveObject {
  @HiveField(0)
  String id;

  @HiveField(1)
  DateTime date;

  @HiveField(2)
  double amount;

  @HiveField(3)
  PaymentMode mode;

  @HiveField(4)
  String? referenceNumber;

  @HiveField(5)
  String? remarks;

  PaymentRecord({
    required this.id,
    required this.date,
    required this.amount,
    required this.mode,
    this.referenceNumber,
    this.remarks,
  });

  factory PaymentRecord.fromJson(Map<String, dynamic> json) => PaymentRecord(
    id: json['id'],
    date: DateTime.parse(json['date']),
    amount: (json['amount'] ?? 0).toDouble(),
    mode: PaymentMode.values[json['mode']],
    referenceNumber: json['referenceNumber'],
    remarks: json['remarks'],
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'date': date.toIso8601String(),
    'amount': amount,
    'mode': mode.index,
    'referenceNumber': referenceNumber,
    'remarks': remarks,
  };
}
