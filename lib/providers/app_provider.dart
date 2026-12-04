import 'package:flutter/material.dart';

import '../models/bill_type.dart';

class AppProvider with ChangeNotifier {
  BillType? _invoiceType;

  BillType? get invoiceType => _invoiceType;

  void updateBillType(BillType? type) {
    _invoiceType = type;
    notifyListeners();
  }
}
