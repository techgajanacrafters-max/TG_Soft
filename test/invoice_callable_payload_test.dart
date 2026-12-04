import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:tgsoft/models/bill_type.dart';
import 'package:tgsoft/models/invoice.dart';
import 'package:tgsoft/models/invoice_item.dart';
import 'package:tgsoft/models/product.dart';
import 'package:tgsoft/services/invoice_callable_payload.dart';

void main() {
  test(
    'builds a JSON-compatible B2B callable payload with all bill details',
    () {
      final invoice = Invoice(
        id: 'invoice-1',
        invoiceNumber: '1126-00001',
        invoiceType: 'B2B',
        billType: BillType.b2b,
        customerName: 'Asha Stores',
        customerPhone: '919876543210',
        customerAddress: 'Market Road',
        gstNumber: 'GSTIN-123',
        panNumber: 'PAN-123',
        orderNumber: 'ORDER-1',
        dcNumber: 'DC-1',
        lrNumber: 'LR-1',
        vehicleNumber: 'TN-01-AB-1234',
        orderDate: DateTime.utc(2026, 11, 19),
        dcDate: DateTime.utc(2026, 11, 20),
        dueDate: DateTime.utc(2026, 12, 20),
        lrDate: DateTime.utc(2026, 11, 21),
        totalBoxes: '2',
        transport: 'TG Transport',
        shopId: 'shop-1',
        type: 'Sales',
        selectedBankId: 'bank-1',
        items: [
          InvoiceItem(
            product: Product.empty(),
            productId: 'product-1',
            productName: 'Saved product',
            sellingPrice: 625.125,
            quantity: 2,
            discount: 0,
          ),
        ],
        discount: 50,
        gst: 216.05,
        paymentMethod: 'UPI',
        deliveryDate: DateTime.utc(2026, 11, 22),
        salesPerson: 'Ravi',
        employeeId: 'employee-1',
        employeeName: 'Kumar',
        date: DateTime.utc(2026, 11, 22, 10, 30),
      );

      final request = buildCreateInvoiceCallableRequest(
        invoice: invoice,
        shopId: 'shop-1',
        actualTotal: 1250.25,
        subtotal: 1200.25,
        grandTotal: 1416.30,
        createdAt: DateTime.utc(2026, 11, 22, 10, 30),
      );
      final decoded = jsonDecode(jsonEncode(request)) as Map<String, dynamic>;
      final payload = decoded['invoice'] as Map<String, dynamic>;
      final items = payload['items'] as List<dynamic>;
      final firstItem = items.single as Map<String, dynamic>;

      expect(decoded['invoiceId'], 'invoice-1');
      expect(payload['shopId'], 'shop-1');
      expect(payload['invoiceNumber'], '1126-00001');
      expect(payload['date'], '2026-11-22T10:30:00.000Z');
      expect(payload['deliveryDate'], '2026-11-22T00:00:00.000Z');
      expect(payload['orderDate'], '2026-11-19T00:00:00.000Z');
      expect(payload['paymentDetails'], {'method': 'UPI'});
      expect(firstItem['productName'], 'Saved product');
      expect(firstItem['quantity'], 2);
      expect(firstItem['lineTotal'], 1250.25);
      expect(payload['grandTotal'], 1416.30);
    },
  );
}
