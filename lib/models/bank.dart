import 'package:hive/hive.dart';

part 'bank.g.dart';

@HiveType(typeId: 11)
class Bank extends HiveObject {
  @HiveField(0)
  String id;

  @HiveField(1)
  String holderName;

  @HiveField(2)
  String accountNumber;

  @HiveField(3)
  String ifscCode;

  @HiveField(4)
  String bankName;

  @HiveField(5)
  bool isDefault;

  @HiveField(6)
  String? branchName;

  Bank({
    required this.id,
    required this.holderName,
    required this.accountNumber,
    required this.ifscCode,
    required this.bankName,
    this.isDefault = false,
    required this.branchName,
  });

  Bank copyWith({
    String? id,
    String? holderName,
    String? accountNumber,
    String? ifscCode,
    String? bankName,
    String? branchName,
  }) {
    return Bank(
      id: id ?? this.id,
      holderName: holderName ?? this.holderName,
      accountNumber: accountNumber ?? this.accountNumber,
      ifscCode: ifscCode ?? this.ifscCode,
      bankName: bankName ?? this.bankName,
      branchName: branchName ?? this.branchName,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'holderName': holderName,
    'accountNumber': accountNumber,
    'ifscCode': ifscCode,
    'bankName': bankName,
    'branchName': branchName,
  };

  factory Bank.fromJson(Map<String, dynamic> json) => Bank(
    id: json['id'],
    holderName: json['holderName'],
    accountNumber: json['accountNumber'],
    ifscCode: json['ifscCode'],
    bankName: json['bankName'],
    branchName: json['branchName'],
  );
}
