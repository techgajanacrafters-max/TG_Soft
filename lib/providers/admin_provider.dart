import 'package:hive/hive.dart';
import 'package:provider/provider.dart';
import 'package:flutter/material.dart';

import '../models/admin.dart';

class AdminProvider extends ChangeNotifier {
  final Box<Admin> _adminBox = Hive.box<Admin>('admins');

  List<Admin> get admins => _adminBox.values.toList();

  void addAdmin(Admin admin) {
    _adminBox.put(admin.id, admin);
    notifyListeners();
  }

  void updateAdmin(Admin admin) {
    _adminBox.put(admin.id, admin);
    notifyListeners();
  }

  void deleteAdmin(String id) {
    _adminBox.delete(id);
    notifyListeners();
  }

  Admin? getAdminById(String id) {
    try {
      return admins.firstWhere((a) => a.id == id);
    } catch (_) {
      return null;
    }
  }
}
