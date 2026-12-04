import 'package:flutter_secure_storage/flutter_secure_storage.dart';

enum UserRole { inventory, admin }

class PinService {
  final _storage = const FlutterSecureStorage();

  static const inventoryDefaultPin = '0000';
  static const _inventoryKey = "inventory_pin";
  static const _adminKey = "admin_pin";

  Future<void> savePin(String pin, UserRole role) async {
    final sanitizedPin = pin.trim();
    if (sanitizedPin.isEmpty) {
      throw ArgumentError('PIN cannot be empty.');
    }

    if (role == UserRole.inventory) {
      if (sanitizedPin != inventoryDefaultPin) {
        throw ArgumentError('The Inventory PIN is fixed at 0000.');
      }
      return;
    }

    final key = _getKey(role);
    await _storage.write(key: key, value: sanitizedPin);
  }

  Future<String?> getPin(UserRole role) async {
    if (role == UserRole.inventory) return inventoryDefaultPin;

    final key = _getKey(role);
    final pin = await _storage.read(key: key);
    return pin == null || pin.trim().isEmpty ? null : pin.trim();
  }

  Future<void> clearPin(UserRole role) async {
    if (role == UserRole.inventory) return;
    await _storage.delete(key: _getKey(role));
  }

  String _getKey(UserRole role) {
    switch (role) {
      case UserRole.inventory:
        return _inventoryKey;
      case UserRole.admin:
        return _adminKey;
    }
  }
}
