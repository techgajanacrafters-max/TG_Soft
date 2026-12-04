import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:tgsoft/models/bank.dart';
import 'package:tgsoft/models/business_owner.dart';
import 'package:tgsoft/models/invoice_history_record.dart';

import 'invoice_pdf_generator.dart';
import 'whatsapp_bill_sharing.dart';

Future<Uint8List> buildInvoiceHistoryPdf({
  required InvoiceHistoryRecord record,
  BusinessOwner? businessOwner,
  Map<String, dynamic>? businessData,
  Bank? bank,
}) {
  if (record.date == null) {
    throw StateError('The saved invoice does not contain an invoice date.');
  }

  return buildInvoicePdfBytes(
    invoice: record.invoice,
    subtotal: record.actualTotal ?? record.subtotal,
    discount: record.discount,
    gstAmount: record.gstAmount,
    grandTotal: record.grandTotal,
    businessOwner: businessOwner,
    bank: bank,
    itemAmounts: record.itemAmounts,
    businessAddress: _firstText(businessData, const [
      'businessAddress',
      'address',
      'ownerAddress',
    ]),
    businessGstNumber: _firstText(businessData, const [
      'gstNumber',
      'gstin',
      'gstNo',
    ]),
    paymentStatus: record.paymentStatus,
    paidAmount: record.paidAmount,
    balanceDue: record.balanceDue,
    inferPaymentStatus: false,
  );
}

Future<File> writeInvoiceHistoryPdfToTemp({
  required InvoiceHistoryRecord record,
  required Uint8List bytes,
}) async {
  final directory = await getTemporaryDirectory();
  final file = File('${directory.path}/${invoiceHistoryFileName(record)}');
  await file.writeAsBytes(bytes, flush: true);
  return file;
}

Future<String?> shareInvoiceHistoryPdf(
  BuildContext context, {
  required InvoiceHistoryRecord record,
  BusinessOwner? businessOwner,
  Map<String, dynamic>? businessData,
  Bank? bank,
}) async {
  final installedApps = await getInstalledWhatsAppApps();
  if (installedApps.isEmpty) {
    throw StateError('Neither WhatsApp nor WhatsApp Business is installed.');
  }

  final selectedApp = installedApps.length == 1
      ? installedApps.single
      : await showDialog<WhatsAppApp>(
          context: context,
          builder: (dialogContext) => SimpleDialog(
            title: const Text('Choose WhatsApp app'),
            children: WhatsAppApp.values
                .where(installedApps.contains)
                .map(
                  (app) => SimpleDialogOption(
                    onPressed: () => Navigator.pop(dialogContext, app),
                    child: Text(app.label),
                  ),
                )
                .toList(),
          ),
        );
  if (selectedApp == null) return null;

  final bytes = await buildInvoiceHistoryPdf(
    record: record,
    businessOwner: businessOwner,
    businessData: businessData,
    bank: bank,
  );
  final file = await writeInvoiceHistoryPdfToTemp(record: record, bytes: bytes);
  await shareInvoicePdfWithWhatsApp(
    app: selectedApp,
    filePath: file.path,
    customerName: record.invoice.customerName,
    customerPhone: record.invoice.customerPhone,
    invoiceNumber: record.invoice.invoiceNumber,
  );
  return 'Opened ${selectedApp.label}; confirm the customer and manually send the attached PDF.';
}

Future<bool> downloadInvoiceHistoryPdf({
  required InvoiceHistoryRecord record,
  BusinessOwner? businessOwner,
  Map<String, dynamic>? businessData,
  Bank? bank,
}) async {
  final bytes = await buildInvoiceHistoryPdf(
    record: record,
    businessOwner: businessOwner,
    businessData: businessData,
    bank: bank,
  );
  return saveInvoicePdfToDevice(
    bytes: bytes,
    fileName: invoiceHistoryFileName(record),
  );
}

String invoiceHistoryFileName(InvoiceHistoryRecord record) {
  final invoiceNumber = record.invoice.invoiceNumber.replaceAll(
    RegExp(r'[^A-Za-z0-9._-]'),
    '_',
  );
  final documentSuffix = record.documentId.length <= 8
      ? record.documentId
      : record.documentId.substring(record.documentId.length - 8);
  final safeDocumentSuffix = documentSuffix.replaceAll(
    RegExp(r'[^A-Za-z0-9._-]'),
    '_',
  );
  return 'TGSoft_${invoiceNumber}_$safeDocumentSuffix.pdf';
}

String? _firstText(Map<String, dynamic>? data, List<String> keys) {
  if (data == null) return null;
  for (final key in keys) {
    final value = data[key];
    if (value is String && value.trim().isNotEmpty) return value.trim();
  }
  return null;
}
