import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tgsoft/models/invoice_history_record.dart';
import 'package:tgsoft/screens/invoice_history_details_page.dart';
import 'package:tgsoft/services/invoice_history_pdf_service.dart';

void main() {
  test('maps saved B2B data and uses exact saved totals', () {
    final date = DateTime(2026, 11, 18, 15, 30);
    final record = InvoiceHistoryRecord.fromMap('doc-12345678', {
      'id': 'doc-12345678',
      'shopId': 'shop-1',
      'receiptNumber': 'REC-000001',
      'billType': 'B2B',
      'date': Timestamp.fromDate(date),
      'customerName': 'Asha Stores',
      'customerPhone': '9876543210',
      'customerAddress': 'Main Street',
      'gstNumber': 'GSTIN-123',
      'paymentMethod': 'UPI',
      'actualTotal': 1250.25,
      'subtotal': 1200.25,
      'discount': 50.0,
      'gst': 216.05,
      'gstAmount': 216.05,
      'grandTotal': 1416.30,
      'items': [
        {
          'productId': 'p-1',
          'productName': 'Saved product',
          'sellingPrice': 625.125,
          'quantity': 2,
          'discount': 0,
          'lineTotal': 1250.25,
        },
      ],
      'paymentDetails': {'method': 'UPI', 'referenceNumber': 'ref-1'},
    });

    expect(record.invoice.invoiceNumber, 'REC-000001');
    expect(record.invoice.invoiceType, 'B2B');
    expect(record.invoice.customerName, 'Asha Stores');
    expect(record.date, date);
    expect(record.actualTotal, 1250.25);
    expect(record.subtotal, 1200.25);
    expect(record.discount, 50);
    expect(record.gstAmount, 216.05);
    expect(record.grandTotal, 1416.30);
    expect(record.itemAmounts, [1250.25]);
    expect(record.paymentStatus, isNull);
    expect(record.paymentDetails['referenceNumber'], 'ref-1');
  });

  test('uses the B2C schema and leaves missing historical totals absent', () {
    final record = InvoiceHistoryRecord.fromMap('b2c-doc', {
      'invoiceNumber': 'REC-000002',
      'invoiceType': 'B2C',
      'customerName': 'Ravi',
      'items': [
        {'productName': 'Single item', 'quantity': 1},
      ],
    });

    expect(record.invoice.invoiceType, 'B2C');
    expect(record.date, isNull);
    expect(record.grandTotal, isNull);
    expect(record.itemAmounts, [isNull]);
    expect(record.paymentStatus, isNull);
  });

  test('reads callable ISO timestamps as local bill dates', () {
    final storedDate = DateTime.utc(2026, 11, 22, 10, 30);
    final record = InvoiceHistoryRecord.fromMap('iso-date', {
      'date': storedDate.toIso8601String(),
      'customerName': 'Ravi',
      'items': const [],
    });

    expect(record.date, storedDate.toLocal());
  });

  test('PDF filename includes invoice number and unique document suffix', () {
    final record = InvoiceHistoryRecord.fromMap('unique-id-12345678', {
      'invoiceNumber': 'REC/000001',
      'customerName': 'Asha',
      'items': const [],
    });

    expect(invoiceHistoryFileName(record), 'TGSoft_REC_000001_12345678.pdf');
  });

  testWidgets('details page displays saved B2B invoice data', (tester) async {
    final record = InvoiceHistoryRecord.fromMap('b2b-detail', {
      'invoiceNumber': 'REC-000003',
      'billType': 'B2B',
      'date': Timestamp.fromDate(DateTime(2026, 11, 18, 15, 30)),
      'customerName': 'Northwind Store',
      'customerPhone': '9876543210',
      'customerAddress': 'Market Road',
      'gstNumber': 'GSTIN-999',
      'paymentMethod': 'UPI',
      'actualTotal': 1000,
      'discount': 50,
      'gstAmount': 171,
      'grandTotal': 1121,
      'items': [
        {
          'productName': 'Saved product',
          'sellingPrice': 1000,
          'quantity': 1,
          'lineTotal': 1000,
        },
      ],
    });

    await tester.pumpWidget(
      MaterialApp(
        home: InvoiceHistoryDetailsPage(
          record: record,
          businessData: const {'businessAddress': 'Business Road'},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('TGSoft'), findsOneWidget);
    expect(find.text('REC-000003'), findsWidgets);
    expect(find.text('Northwind Store'), findsOneWidget);
    expect(find.text('Market Road'), findsOneWidget);
    expect(find.text('GSTIN-999'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('Saved product'), 300);
    expect(find.text('Saved product'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('₹1121.00'), 300);
    expect(find.text('₹1121.00'), findsOneWidget);
    expect(find.byTooltip('Share Invoice PDF'), findsOneWidget);
    expect(find.byTooltip('Download Invoice PDF'), findsOneWidget);
  });
}
