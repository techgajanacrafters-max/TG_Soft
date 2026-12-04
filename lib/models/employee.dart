class Employee {
  final String id;
  final String name;
  final String phone;
  final String email;
  final String designation;
  final String address;
  final String attendancePin;
  final String shopId;
  final String adminId;
  final DateTime createdAt;

  const Employee({
    required this.id,
    required this.name,
    required this.phone,
    required this.email,
    required this.designation,
    required this.address,
    required this.attendancePin,
    required this.shopId,
    required this.adminId,
    required this.createdAt,
  });

  factory Employee.fromJson(Map<String, dynamic> json, String id) {
    final rawCreatedAt = json['createdAt'];
    final rawPin = json['attendancePin'];
    return Employee(
      id: id,
      name: json['name'] as String? ?? '',
      phone: json['phone'] as String? ?? '',
      email: json['email'] as String? ?? '',
      designation: json['designation'] as String? ?? '',
      address: json['address'] as String? ?? '',
      attendancePin: rawPin is String
          ? rawPin
          : rawPin is int
          ? rawPin.toString()
          : '',
      shopId: json['shopId'] as String? ?? '',
      adminId: json['adminId'] as String? ?? '',
      createdAt: rawCreatedAt is DateTime
          ? rawCreatedAt
          : rawCreatedAt is String
          ? DateTime.tryParse(rawCreatedAt) ?? DateTime.now()
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => {
    'name': name,
    'phone': phone,
    'email': email,
    'designation': designation,
    'address': address,
    'attendancePin': attendancePin,
    'shopId': shopId,
    'adminId': adminId,
    'createdAt': createdAt.toIso8601String(),
  };
}
