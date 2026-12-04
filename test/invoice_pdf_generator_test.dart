import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tgsoft/models/bank.dart';
import 'package:tgsoft/models/bill_type.dart';
import 'package:tgsoft/models/business_owner.dart';
import 'package:tgsoft/models/invoice.dart';
import 'package:tgsoft/models/invoice_item.dart';
import 'package:tgsoft/models/product.dart';
import 'package:tgsoft/services/invoice_pdf_generator.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'builds a multi-page invoice with long item names and profile data',
    () async {
      final items = List.generate(
        36,
        (index) => InvoiceItem(
          productId: 'product-$index',
          productName:
              'Product $index with a long descriptive name that should wrap '
              'without overlapping invoice amounts',
          sellingPrice: 1250,
          quantity: 2,
          discount: 10,
          product: Product.empty(),
        ),
      );
      final invoice = Invoice(
        id: 'pdf-test',
        invoiceNumber: '2026-00001',
        customerName: 'Test Customer',
        customerPhone: '9876543210',
        customerAddress: 'Test Address',
        date: DateTime(2026, 11, 18, 12, 30),
        items: items,
        billType: BillType.b2b,
        invoiceType: 'B2B',
        paymentMethod: 'UPI',
        employeeName: 'Sales Employee',
        gstNumber: 'GST-TEST',
        panNumber: 'PAN-TEST',
      );
      final owner = BusinessOwner(
        uid: 'owner-id',
        shopId: 'shop-id',
        businessName: 'Profile Business',
        ownerName: 'Business Owner',
        mobileNumber: '9876543210',
        email: 'owner@example.test',
        createdAt: DateTime(2026, 1, 1),
      );
      final bank = Bank(
        id: 'bank-id',
        holderName: 'Business Owner',
        accountNumber: '1234567890',
        ifscCode: 'TEST0001',
        bankName: 'Test Bank',
        branchName: 'Main Branch',
      );

      final bytes = await buildInvoicePdfBytes(
        invoice: invoice,
        subtotal: 90000,
        discount: 100,
        gstAmount: 16117.2,
        grandTotal: 105657.2,
        businessOwner: owner,
        bank: bank,
      );
      await File(
        '${Directory.systemTemp.path}\\TGSoft_B2B_preview.pdf',
      ).writeAsBytes(bytes);

      final b2cInvoice = Invoice(
        id: 'pdf-test-b2c',
        invoiceNumber: '2026-00002',
        customerName: 'B2C Test Customer',
        customerPhone: '9876543210',
        date: DateTime(2026, 11, 18, 12, 45),
        items: items.take(2).toList(),
        billType: BillType.b2c,
        invoiceType: 'B2C',
        paymentMethod: 'Cash',
      );
      final b2cBytes = await buildInvoicePdfBytes(
        invoice: b2cInvoice,
        subtotal: 5000,
        discount: 0,
        gstAmount: 900,
        grandTotal: 5900,
        businessOwner: owner,
      );
      await File(
        '${Directory.systemTemp.path}\\TGSoft_B2C_preview.pdf',
      ).writeAsBytes(b2cBytes);

      expect(latin1.decode(bytes.take(5).toList()), '%PDF-');
      final pageCount = RegExp(
        r'/Count\s+(\d+)',
      ).firstMatch(latin1.decode(bytes, allowInvalid: true));
      expect(pageCount, isNotNull);
      expect(int.parse(pageCount!.group(1)!), greaterThan(1));
    },
  );
}
