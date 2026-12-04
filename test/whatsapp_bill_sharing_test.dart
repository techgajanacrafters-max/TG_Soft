import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tgsoft/models/bill_type.dart';
import 'package:tgsoft/models/invoice.dart';
import 'package:tgsoft/models/invoice_item.dart';
import 'package:tgsoft/models/product.dart';
import 'package:tgsoft/services/whatsapp_bill_sharing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('normalizeIndianMobileNumber', () {
    test('adds the country code to a 10-digit Indian mobile number', () {
      expect(normalizeIndianMobileNumber('6380401950'), '916380401950');
    });

    test('does not duplicate an existing +91 country code', () {
      expect(normalizeIndianMobileNumber('+91 63804-01950'), '916380401950');
    });

    test('removes a domestic leading zero before adding the country code', () {
      expect(normalizeIndianMobileNumber('06380401950'), '916380401950');
    });

    test('rejects invalid Indian mobile numbers', () {
      expect(() => normalizeIndianMobileNumber('12345'), throwsFormatException);
    });
  });

  group('buildWhatsAppClickToChatUri', () {
    test('targets the normalized customer number and encodes the message', () {
      const message = 'Invoice #TG-123: Total ₹1,234.50';
      final uri = buildWhatsAppClickToChatUri(
        customerPhone: '+91 63804-01950',
        message: message,
      );

      expect(uri.scheme, 'https');
      expect(uri.host, 'wa.me');
      expect(uri.path, '/916380401950');
      expect(uri.queryParameters['text'], message);
    });
  });

  group('WhatsApp app selection', () {
    test('recognizes Normal WhatsApp and WhatsApp Business packages', () {
      expect(
        parseInstalledWhatsAppApps([
          'com.whatsapp',
          'com.whatsapp.w4b',
          'com.example.other',
        ]),
        {WhatsAppApp.normal, WhatsAppApp.business},
      );
    });

    test('recognizes either app when installed alone', () {
      expect(parseInstalledWhatsAppApps(['com.whatsapp']), {
        WhatsAppApp.normal,
      });
      expect(parseInstalledWhatsAppApps(['com.whatsapp.w4b']), {
        WhatsAppApp.business,
      });
      expect(parseInstalledWhatsAppApps([]), isEmpty);
    });

    test('queries installed apps through the Android bridge', () async {
      const channel = MethodChannel('com.tgsoft.app/whatsapp');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => ['com.whatsapp.w4b'],
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      expect(await getInstalledWhatsAppApps(), {WhatsAppApp.business});
    });

    test('opens the requested package through the Android bridge', () async {
      const channel = MethodChannel('com.tgsoft.app/whatsapp');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      final uri = buildWhatsAppAppChatUri(
        customerPhone: '6380401950',
        message: 'Invoice: TG-123',
      );
      for (final app in WhatsAppApp.values) {
        await openWhatsAppApp(app, uri);
      }

      expect(calls.map((call) => call.arguments['packageName']), [
        'com.whatsapp',
        'com.whatsapp.w4b',
      ]);
      expect(
        calls.every((call) => call.arguments['uri'] == uri.toString()),
        isTrue,
      );
    });

    test('shares the selected invoice PDF with its saved customer details', () async {
      const channel = MethodChannel('com.tgsoft.app/whatsapp');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      MethodCall? capturedCall;
      messenger.setMockMethodCallHandler(channel, (call) async {
        capturedCall = call;
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      await shareInvoicePdfWithWhatsApp(
        app: WhatsAppApp.business,
        filePath: r'C:\cache\TGSoft_REC-000001.pdf',
        customerName: 'Asha Stores',
        customerPhone: '9876543210',
        invoiceNumber: 'REC-000001',
      );

      expect(capturedCall?.method, 'shareInvoicePdf');
      expect(capturedCall?.arguments, {
        'packageName': 'com.whatsapp.w4b',
        'filePath': r'C:\cache\TGSoft_REC-000001.pdf',
        'customerName': 'Asha Stores',
        'customerPhone': '9876543210',
        'invoiceNumber': 'REC-000001',
      });
    });

    test('saves exact PDF bytes using the Android document picker', () async {
      const channel = MethodChannel('com.tgsoft.app/whatsapp');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      MethodCall? capturedCall;
      messenger.setMockMethodCallHandler(channel, (call) async {
        capturedCall = call;
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final bytes = Uint8List.fromList([37, 80, 68, 70]);

      expect(
        await saveInvoicePdfToDevice(
          bytes: bytes,
          fileName: 'TGSoft_REC-000001_12345678.pdf',
        ),
        isTrue,
      );
      expect(capturedCall?.method, 'saveInvoicePdf');
      expect(capturedCall?.arguments['bytes'], bytes);
      expect(
        capturedCall?.arguments['fileName'],
        'TGSoft_REC-000001_12345678.pdf',
      );
    });
  });

  test('builds the selected-app chat URI with phone and bill details', () {
    const message = 'Hello customer\nInvoice: TG-123\nTotal: ₹1,234.50';
    final uri = buildWhatsAppAppChatUri(
      customerPhone: '+91 63804-01950',
      message: message,
    );

    expect(uri.scheme, 'whatsapp');
    expect(uri.host, 'send');
    expect(uri.queryParameters['phone'], '916380401950');
    expect(uri.queryParameters['text'], message);
  });

  group('buildBillDetailsWhatsAppMessage', () {
    test('uses invoice values in the complete bill message', () {
      final invoice = Invoice(
        id: 'invoice-id',
        invoiceNumber: 'TG-2026-001',
        customerName: 'Asha',
        customerPhone: '916380401950',
        date: DateTime(2026, 11, 18),
        deliveryDate: DateTime(2026, 11, 20),
        items: [
          InvoiceItem(
            product: Product.empty(),
            productId: 'product-id',
            productName: 'TGSoft Lamp',
            sellingPrice: 1250,
            quantity: 2,
          ),
        ],
        billType: BillType.b2c,
        invoiceType: 'B2C',
        employeeName: 'Ravi',
        paymentMethod: 'UPI',
      );

      final message = buildBillDetailsWhatsAppMessage(
        invoice: invoice,
        subtotal: 2500,
        discount: 100,
        gst: 432,
        grandTotal: 2832,
      );

      expect(
        message,
        'Hello Asha,\n\n'
        'Here are the details of your TGSoft bill.\n\n'
        'Invoice: TG-2026-001\n'
        'Date: 18/11/2026\n'
        'Bill type: B2C\n'
        'Customer phone: +916380401950\n'
        'Prepared by: Ravi\n'
        'Delivery date: 20/11/2026\n'
        'Payment method: UPI\n\n'
        'Items:\n'
        'TGSoft Lamp x 2: ₹2500.00\n\n'
        'Subtotal: ₹2500.00\n'
        'Discount: ₹100.00\n'
        'GST: ₹432.00\n'
        'Total: ₹2832.00\n\n'
        'Thank you for shopping with TGSoft.',
      );
      expect(message, isNot(contains('http')));

      final chatUri = buildWhatsAppAppChatUri(
        customerPhone: invoice.customerPhone,
        message: message,
      );
      expect(chatUri.queryParameters['phone'], '916380401950');
      expect(chatUri.queryParameters['text'], message);
    });
  });
}
