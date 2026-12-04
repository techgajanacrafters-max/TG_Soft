import 'package:hive/hive.dart';

part 'payment_type.g.dart';

@HiveType(typeId: 3)
enum PaymentType {
  @HiveField(0)
  cash,

  @HiveField(1)
  credit,

  @HiveField(2)
  emi,
}
