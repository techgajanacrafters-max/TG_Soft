import 'dart:collection';

import 'package:tgsoft/models/bill_type.dart';
import 'package:tgsoft/models/invoice.dart';
import 'package:tgsoft/models/purchase_item.dart';

class BillCheckoutDraft {
  BillCheckoutDraft({
    required this.billType,
    Iterable<PurchaseItem> cartItems = const [],
    this.gstEnabled = true,
    this.paymentMethod = 'Cash',
    this.type = 'Sales',
    this.selectedEmployeeId,
    this.deliveryDate,
  }) : cartItems = cartItems.map((item) => item.copyWith()).toList();

  List<PurchaseItem> cartItems;
  BillType billType;
  String customerName = '';
  String phone = '';
  String address = '';
  String salesPerson = '';
  String notes = '';
  String discount = '0';
  String gstIn = '';
  String panNo = '';
  String orderNumber = '';
  String dcNumber = '';
  String lrNumber = '';
  String vehicleNumber = '';
  String totalBoxes = '';
  String transport = '';
  String orderDateText = '';
  String dcDateText = '';
  String lrDateText = '';
  String dueDateText = '';
  DateTime? deliveryDate;
  DateTime? orderDate;
  DateTime? dcDate;
  DateTime? dueDate;
  DateTime? lrDate;
  String? selectedBankId;
  String? selectedDealerId;
  String? selectedEmployeeId;
  bool gstEnabled;
  String paymentMethod;
  String type;
  String? error;
  String? invoiceId;
  String? invoiceNumber;
  bool isSaved = false;
  bool whatsAppLaunched = false;
  Invoice? savedInvoice;
  double? savedSubtotal;
  double? savedDiscount;
  double? savedGst;
  double? savedGrandTotal;

  BillCheckoutDraft copy() {
    final duplicate =
        BillCheckoutDraft(
            billType: billType,
            cartItems: cartItems,
            gstEnabled: gstEnabled,
            paymentMethod: paymentMethod,
            type: type,
            selectedEmployeeId: selectedEmployeeId,
            deliveryDate: deliveryDate,
          )
          ..customerName = customerName
          ..phone = phone
          ..address = address
          ..salesPerson = salesPerson
          ..notes = notes
          ..discount = discount
          ..gstIn = gstIn
          ..panNo = panNo
          ..orderNumber = orderNumber
          ..dcNumber = dcNumber
          ..lrNumber = lrNumber
          ..vehicleNumber = vehicleNumber
          ..totalBoxes = totalBoxes
          ..transport = transport
          ..orderDateText = orderDateText
          ..dcDateText = dcDateText
          ..lrDateText = lrDateText
          ..dueDateText = dueDateText
          ..orderDate = orderDate
          ..dcDate = dcDate
          ..dueDate = dueDate
          ..lrDate = lrDate
          ..selectedBankId = selectedBankId
          ..selectedDealerId = selectedDealerId
          ..error = error
          ..invoiceId = invoiceId
          ..invoiceNumber = invoiceNumber
          ..isSaved = isSaved
          ..whatsAppLaunched = whatsAppLaunched
          ..savedInvoice = savedInvoice
          ..savedSubtotal = savedSubtotal
          ..savedDiscount = savedDiscount
          ..savedGst = savedGst
          ..savedGrandTotal = savedGrandTotal;
    return duplicate;
  }
}

class BillCheckoutDraftCollection extends IterableBase<BillCheckoutDraft> {
  final List<BillCheckoutDraft> _drafts = [];
  int activeIndex = 0;

  @override
  Iterator<BillCheckoutDraft> get iterator => _drafts.iterator;

  @override
  int get length => _drafts.length;

  @override
  bool get isEmpty => _drafts.isEmpty;

  Iterable<BillCheckoutDraft> get pendingBills =>
      _drafts.where((draft) => !draft.isSaved);

  BillCheckoutDraft operator [](int index) => _drafts[index];

  void add(BillCheckoutDraft draft) {
    _drafts.add(draft);
    if (_drafts.length == 1) activeIndex = 0;
  }

  int indexOf(BillCheckoutDraft draft) => _drafts.indexOf(draft);

  int indexWhere(bool Function(BillCheckoutDraft) test) =>
      _drafts.indexWhere(test);

  BillCheckoutDraft removeAt(int index) {
    final removed = _drafts.removeAt(index);
    if (_drafts.isEmpty) {
      activeIndex = 0;
    } else if (index < activeIndex) {
      activeIndex--;
    } else if (index == activeIndex && activeIndex >= _drafts.length) {
      activeIndex = _drafts.length - 1;
    }
    return removed;
  }

  void select(int index) {
    RangeError.checkValidIndex(index, _drafts);
    activeIndex = index;
  }

  void clear() {
    _drafts.clear();
    activeIndex = 0;
  }
}
