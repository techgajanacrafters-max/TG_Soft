import '../models/sales_invoice.dart';

void upsertSalesInvoiceById(
  List<SalesInvoice> sales,
  SalesInvoice invoice, {
  bool insertAtFront = false,
}) {
  final matchingIndices = <int>[];
  for (var index = 0; index < sales.length; index++) {
    if (sales[index].id == invoice.id &&
        sales[index].shopId == invoice.shopId) {
      matchingIndices.add(index);
    }
  }

  if (matchingIndices.isEmpty) {
    if (insertAtFront) {
      sales.insert(0, invoice);
    } else {
      sales.add(invoice);
    }
    return;
  }

  if (insertAtFront) {
    for (final index in matchingIndices.reversed) {
      sales.removeAt(index);
    }
    sales.insert(0, invoice);
    return;
  }

  sales[matchingIndices.first] = invoice;
  for (final index in matchingIndices.skip(1).toList().reversed) {
    sales.removeAt(index);
  }
}
