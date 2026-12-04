import 'package:hive/hive.dart';

part 'payment_mode.g.dart';

@HiveType(typeId: 5)
enum PaymentMode {
  @HiveField(0)
  cash,

  @HiveField(1)
  bankTransfer,

  @HiveField(2)
  cheque,

  @HiveField(3)
  upi,

  @HiveField(4)
  credit,
}
