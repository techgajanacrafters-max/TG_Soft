import 'package:hive/hive.dart';
import 'package:tgsoft/models/payment_terms.dart';

part 'dealer.g.dart';

@HiveType(typeId: 1)
class Dealer extends HiveObject {
  @HiveField(0)
  String id;

  @HiveField(1)
  String name;

  @HiveField(2)
  String phone;

  @HiveField(3)
  String email;

  @HiveField(4)
  String address;

  @HiveField(5)
  String gstin;

  @HiveField(6)
  PaymentTerms paymentTerms;

  @HiveField(7)
  DateTime createdAt;

  @HiveField(8)
  String? pan;

  Dealer({
    required this.id,
    required this.name,
    required this.phone,
    required this.email,
    required this.address,
    required this.gstin,
    required this.paymentTerms,
    this.pan,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  factory Dealer.empty() {
    return Dealer(
      id: 'empty',
      name: 'Unknown Dealer',
      phone: 'N/A',
      email: 'N/A',
      address: 'Address not available',
      gstin: '',
      pan: '',
      paymentTerms: PaymentTerms.cash(),
    );
  }

  factory Dealer.fromJson(Map<String, dynamic> json) => Dealer(
    id: json['id'],
    name: json['name'],
    phone: json['phone'],
    email: json['email'],
    address: json['address'],
    gstin: json['gstin'],
    pan: json['pan'],
    paymentTerms: PaymentTerms.fromJson(json['paymentTerms']),
    createdAt: DateTime.parse(json['createdAt']),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'phone': phone,
    'email': email,
    'address': address,
    'gstin': gstin,
    'pan': pan,
    'paymentTerms': paymentTerms.toJson(),
    'createdAt': createdAt.toIso8601String(),
  };

  Dealer copyWith({
    String? id,
    String? name,
    String? phone,
    String? email,
    String? address,
    String? gstin,
    String? pan,
    PaymentTerms? paymentTerms,
    DateTime? createdAt,
  }) {
    return Dealer(
      id: id ?? this.id,
      name: name ?? this.name,
      phone: phone ?? this.phone,
      email: email ?? this.email,
      address: address ?? this.address,
      gstin: gstin ?? this.gstin,
      pan: pan ?? this.pan,
      paymentTerms: paymentTerms ?? this.paymentTerms,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}
