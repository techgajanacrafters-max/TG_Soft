import 'package:flutter/material.dart';
import 'package:hive/hive.dart';

import '../models/bank.dart';

class BankProvider extends ChangeNotifier {
  final Box<Bank> _bankBox = Hive.box<Bank>('banks');

  List<Bank> get banks => _bankBox.values.toList();

  void addBank(Bank bank) {
    _bankBox.put(bank.id, bank);
    notifyListeners();
  }

  void updateBank(Bank bank) {
    _bankBox.put(bank.id, bank);
    notifyListeners();
  }

  void deleteBank(String id) {
    _bankBox.delete(id);
    notifyListeners();
  }

  Bank? getDefaultBank() {
    try {
      return banks.firstWhere((b) => b.isDefault);
    } catch (_) {
      return null;
    }
  }

  void setDefault(String id) {
    for (var bank in banks) {
      bank.isDefault = bank.id == id;
      bank.save();
    }
    notifyListeners();
  }
}
