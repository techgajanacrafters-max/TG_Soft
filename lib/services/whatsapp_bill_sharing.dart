import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:tgsoft/models/bill_type.dart';
import 'package:tgsoft/models/invoice.dart';

const _whatsAppChannel = MethodChannel('com.tgsoft.app/whatsapp');

enum WhatsAppApp {
  normal('com.whatsapp', 'WhatsApp'),
  business('com.whatsapp.w4b', 'WhatsApp Business');

  const WhatsAppApp(this.packageName, this.label);

  final String packageName;
  final String label;
}

Set<WhatsAppApp> parseInstalledWhatsAppApps(Iterable<String> packageNames) {
  final installedPackages = packageNames.toSet();
  return WhatsAppApp.values
      .where((app) => installedPackages.contains(app.packageName))
      .toSet();
}

Future<Set<WhatsAppApp>> getInstalledWhatsAppApps() async {
  final packageNames = await _whatsAppChannel.invokeListMethod<String>(
    'getInstalledWhatsAppApps',
  );
  return parseInstalledWhatsAppApps(packageNames ?? const []);
}

Future<void> openWhatsAppApp(WhatsAppApp app, Uri chatUri) async {
  await _whatsAppChannel.invokeMethod<void>('openWhatsAppApp', {
    'packageName': app.packageName,
    'uri': chatUri.toString(),
  });
}

Future<void> shareInvoicePdfWithWhatsApp({
  required WhatsAppApp app,
  required String filePath,
  required String customerName,
  required String customerPhone,
  required String invoiceNumber,
}) async {
  await _whatsAppChannel.invokeMethod<void>('shareInvoicePdf', {
    'packageName': app.packageName,
    'filePath': filePath,
    'customerName': customerName,
    'customerPhone': customerPhone,
    'invoiceNumber': invoiceNumber,
  });
}

Future<bool> saveInvoicePdfToDevice({
  required Uint8List bytes,
  required String fileName,
}) async {
  return await _whatsAppChannel.invokeMethod<bool>('saveInvoicePdf', {
        'bytes': bytes,
        'fileName': fileName,
      }) ??
      false;
}

String normalizeIndianMobileNumber(String value) {
  var digits = value.replaceAll(RegExp(r'\D'), '');

  if (digits.startsWith('0091') && digits.length == 14) {
    digits = digits.substring(4);
  } else if (digits.startsWith('91') && digits.length == 12) {
    digits = digits.substring(2);
  } else if (digits.startsWith('0') && digits.length == 11) {
    digits = digits.substring(1);
  }

  if (!RegExp(r'^[6-9]\d{9}$').hasMatch(digits)) {
    throw const FormatException('Enter a valid 10-digit Indian mobile number.');
  }

  return '91$digits';
}

Uri buildWhatsAppClickToChatUri({
  required String customerPhone,
  required String message,
}) {
  final formattedPhone = normalizeIndianMobileNumber(customerPhone);
  return Uri.https('wa.me', '/$formattedPhone', {'text': message});
}

Uri buildWhatsAppAppChatUri({
  required String customerPhone,
  required String message,
}) {
  return Uri(
    scheme: 'whatsapp',
    host: 'send',
    queryParameters: {
      'phone': normalizeIndianMobileNumber(customerPhone),
      'text': message,
    },
  );
}

String buildBillDetailsWhatsAppMessage({
  required Invoice invoice,
  required double subtotal,
  required double discount,
  required double gst,
  required double grandTotal,
}) {
  final billType = switch (invoice.billType) {
    BillType.b2b => 'B2B',
    BillType.b2c => 'B2C',
    null => invoice.invoiceType,
  };
  final employeeName = invoice.employeeName?.trim();
  final preparedBy = employeeName == null || employeeName.isEmpty
      ? invoice.salesPerson?.trim() ?? ''
      : employeeName;
  final customerPhone = invoice.customerPhone.trim();
  final formattedPhone = customerPhone.isEmpty || customerPhone.startsWith('+')
      ? customerPhone
      : '+$customerPhone';
  final deliveryDate = invoice.deliveryDate;
  final dateFormat = DateFormat('dd/MM/yyyy');
  final message = StringBuffer()
    ..writeln('Hello ${invoice.customerName},')
    ..writeln()
    ..writeln('Here are the details of your TGSoft bill.')
    ..writeln()
    ..writeln('Invoice: ${invoice.invoiceNumber}')
    ..writeln('Date: ${dateFormat.format(invoice.date)}')
    ..writeln('Bill type: $billType')
    ..writeln('Customer phone: $formattedPhone')
    ..writeln('Prepared by: $preparedBy')
    ..writeln(
      'Delivery date: ${deliveryDate == null ? '' : dateFormat.format(deliveryDate)}',
    )
    ..writeln('Payment method: ${invoice.paymentMethod}')
    ..writeln()
    ..writeln('Items:');
  for (final item in invoice.items) {
    message.writeln(
      '${item.productName} x ${item.quantity}: '
      '₹${item.total.toStringAsFixed(2)}',
    );
  }
  message
    ..writeln()
    ..writeln('Subtotal: ₹${subtotal.toStringAsFixed(2)}')
    ..writeln('Discount: ₹${discount.toStringAsFixed(2)}')
    ..writeln('GST: ₹${gst.toStringAsFixed(2)}')
    ..writeln('Total: ₹${grandTotal.toStringAsFixed(2)}')
    ..writeln()
    ..writeln('Thank you for shopping with TGSoft.');
  return message.toString().trimRight();
}
