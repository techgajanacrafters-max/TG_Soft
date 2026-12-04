import 'package:cloud_firestore/cloud_firestore.dart';

class BusinessOwner {
  final String uid;
  final String shopId;
  final String businessName;
  final String ownerName;
  final String mobileNumber;
  final String email;
  final String? logoUrl;
  final DateTime createdAt;

  const BusinessOwner({
    required this.uid,
    required this.shopId,
    required this.businessName,
    required this.ownerName,
    required this.mobileNumber,
    required this.email,
    this.logoUrl,
    required this.createdAt,
  });

  Map<String, dynamic> toJson() => {
    'uid': uid,
    'shopId': shopId,
    'businessName': businessName,
    'ownerName': ownerName,
    'mobileNumber': mobileNumber,
    'email': email,
    'logoUrl': logoUrl,
    'createdAt': createdAt.toIso8601String(),
  };

  factory BusinessOwner.fromJson(Map<String, dynamic> json) => BusinessOwner(
    uid: json['uid'] as String,
    shopId:
        (json['shopId'] ?? json['businessId'] ?? json['ownerId'] ?? json['uid'])
            as String,
    businessName: json['businessName'] as String,
    ownerName: json['ownerName'] as String,
    mobileNumber: json['mobileNumber'] as String,
    email: json['email'] as String,
    logoUrl: json['logoUrl'] as String?,
    createdAt: json['createdAt'] is Timestamp
        ? (json['createdAt'] as Timestamp).toDate()
        : DateTime.parse(json['createdAt'] as String),
  );
}
