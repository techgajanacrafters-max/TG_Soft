// lib/providers/template_provider.dart
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:hive/hive.dart';

import '../models/message_template.dart';

class TemplateProvider extends ChangeNotifier {
  late Box<MessageTemplate> _templateBox;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  List<MessageTemplate> _templates = [];
  List<StreamSubscription> _subscriptions = [];

  TemplateProvider() {
    _templateBox = Hive.box<MessageTemplate>('templatesBox');
    _loadTemplates();
    _setupRealtimeListener();
  }

  List<MessageTemplate> get templates => _templates;

  void _loadTemplates() {
    _templates = _templateBox.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    notifyListeners();
  }

  void _setupRealtimeListener() {
    _subscriptions.add(
      _firestore.collection('message_templates').snapshots().listen((snapshot) {
        for (var docChange in snapshot.docChanges) {
          final data = docChange.doc.data() as Map<String, dynamic>;
          final template = MessageTemplate.fromJson(data);

          switch (docChange.type) {
            case DocumentChangeType.added:
            case DocumentChangeType.modified:
              final index = _templates.indexWhere((t) => t.id == template.id);
              if (index != -1) {
                _templates[index] = template;
              } else {
                _templates.insert(0, template);
              }
              _templateBox.put(template.id, template);
              break;

            case DocumentChangeType.removed:
              _templates.removeWhere((t) => t.id == template.id);
              _templateBox.delete(template.id);
              break;
          }
        }
        _templates.sort((a, b) => b.createdAt.compareTo(a.createdAt));
        notifyListeners();
      }),
    );
  }

  Future<void> addTemplate(MessageTemplate template) async {
    _templates.insert(0, template);
    _templateBox.put(template.id, template);
    notifyListeners();

    try {
      await _firestore
          .collection('message_templates')
          .doc(template.id)
          .set(template.toJson());
    } catch (e) {
      print('Failed to save template: $e');
    }
  }

  Future<void> deleteTemplate(String id) async {
    _templates.removeWhere((t) => t.id == id);
    _templateBox.delete(id);
    notifyListeners();

    try {
      await _firestore.collection('message_templates').doc(id).delete();
    } catch (e) {
      print('Failed to delete template: $e');
    }
  }

  String replacePlaceholders(
    String content, {
    required String kidsName,
    required String customerName,
    required String phone,
    required String dob,
    required int daysUntil,
  }) {
    return content
        .replaceAll('{kidsName}', kidsName)
        .replaceAll('{customerName}', customerName)
        .replaceAll('{phone}', phone)
        .replaceAll('{dob}', dob)
        .replaceAll('{days}', daysUntil.toString());
  }

  @override
  void dispose() {
    for (var subscription in _subscriptions) {
      subscription.cancel();
    }
    super.dispose();
  }
}
