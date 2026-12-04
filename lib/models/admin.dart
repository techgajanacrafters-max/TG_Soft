import 'package:hive/hive.dart';

part 'admin.g.dart';

@HiveType(typeId: 12)
class Admin extends HiveObject {
  @HiveField(0)
  String id;

  @HiveField(1)
  String name;

  @HiveField(2)
  String email;

  @HiveField(3)
  String phone;

  @HiveField(4)
  String pan;

  @HiveField(5)
  String gstin;

  @HiveField(6)
  String address;

  @HiveField(7)
  String? imagePath;

  Admin({
    required this.id,
    required this.name,
    required this.email,
    required this.phone,
    required this.pan,
    required this.gstin,
    required this.address,
    this.imagePath,
  });

  Admin copyWith({
    String? id,
    String? name,
    String? email,
    String? phone,
    String? pan,
    String? gstin,
    String? address,
    String? imagePath,
  }) {
    return Admin(
      id: id ?? this.id,
      name: name ?? this.name,
      email: email ?? this.email,
      phone: phone ?? this.phone,
      pan: pan ?? this.pan,
      gstin: gstin ?? this.gstin,
      address: address ?? this.address,
      imagePath: imagePath ?? this.imagePath,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'email': email,
    'phone': phone,
    'pan': pan,
    'gstin': gstin,
    'address': address,
    'imagePath': imagePath,
  };

  factory Admin.fromJson(Map<String, dynamic> json) => Admin(
    id: json['id'],
    name: json['name'],
    email: json['email'],
    phone: json['phone'],
    pan: json['pan'],
    gstin: json['gstin'],
    address: json['address'],
    imagePath: json['imagePath'],
  );
}
