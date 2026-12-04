// lib/models/message_template.dart
import 'package:hive/hive.dart';

part 'message_template.g.dart';

@HiveType(typeId: 15)
class MessageTemplate {
  @HiveField(0)
  String id;

  @HiveField(1)
  String name;

  @HiveField(2)
  String content;

  @HiveField(3)
  DateTime createdAt;

  MessageTemplate({
    required this.id,
    required this.name,
    required this.content,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'content': content,
    'createdAt': createdAt.toIso8601String(),
  };

  factory MessageTemplate.fromJson(Map<String, dynamic> json) =>
      MessageTemplate(
        id: json['id'],
        name: json['name'],
        content: json['content'],
        createdAt: DateTime.parse(json['createdAt']),
      );
}
