import 'package:flutter_test/flutter_test.dart';
import 'package:tgsoft/models/bill_type.dart';
import 'package:tgsoft/models/payment_mode.dart';
import 'package:tgsoft/models/sales_invoice.dart';
import 'package:tgsoft/services/sales_invoice_list.dart';

void main() {
  group('upsertSalesInvoiceById', () {
    test('updates an existing sale instead of adding a duplicate', () {
      final existing = _sale(id: 'invoice-1', customerName: 'Old name');
      final other = _sale(id: 'invoice-2');
      final updated = _sale(id: 'invoice-1', customerName: 'Updated name');
      final sales = [existing, other];

      upsertSalesInvoiceById(sales, updated);

      expect(sales, [updated, other]);
      expect(sales.first.customerName, 'Updated name');
    });

    test('removes pre-existing duplicates for the same shop and ID', () {
      final first = _sale(id: 'invoice-1', customerName: 'First');
      final duplicate = _sale(id: 'invoice-1', customerName: 'Duplicate');
      final updated = _sale(id: 'invoice-1', customerName: 'Updated');
      final sales = [first, duplicate];

      upsertSalesInvoiceById(sales, updated);

      expect(sales, [updated]);
    });

    test('keeps same-ID invoices from different shops separate', () {
      final shopA = _sale(id: 'invoice-1', shopId: 'shop-a');
      final shopB = _sale(id: 'invoice-1', shopId: 'shop-b');
      final sales = [shopA];

      upsertSalesInvoiceById(sales, shopB);

      expect(sales, [shopA, shopB]);
    });

    test(
      'moves a repeated local addition to the front without duplicating',
      () {
        final existing = _sale(id: 'invoice-1');
        final other = _sale(id: 'invoice-2');
        final updated = _sale(id: 'invoice-1', customerName: 'Updated');
        final sales = [other, existing];

        upsertSalesInvoiceById(sales, updated, insertAtFront: true);

        expect(sales, [updated, other]);
      },
    );
  });
}

SalesInvoice _sale({
  required String id,
  String customerName = 'Customer',
  String? shopId = 'shop-a',
}) {
  return SalesInvoice(
    id: id,
    invoiceNumber: id,
    customerName: customerName,
    customerPhone: '',
    date: DateTime(2026, 1, 1),
    items: [],
    paymentMode: PaymentMode.cash,
    billType: BillType.b2c,
    grandTotal: 0,
    shopId: shopId,
  );
}
