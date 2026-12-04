import 'package:hive/hive.dart';

part 'bill_type.g.dart';

@HiveType(typeId: 13)
enum BillType {
  @HiveField(0)
  b2c,

  @HiveField(1)
  b2b,
}
