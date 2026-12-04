import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:tgsoft/models/bank.dart';
import 'package:tgsoft/models/business_owner.dart';
import 'package:tgsoft/models/invoice.dart';
import 'package:tgsoft/models/invoice_item.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:path_provider/path_provider.dart';
import 'package:tamil_pdf_shaper/tamil_pdf_shaper.dart';

const String tgSoftLogoAsset = 'assets/logo/tg logo.jpeg';

Future<File> generateInvoicePdf({
  required Invoice invoice,
  required double? subtotal,
  required double? discount,
  required double? gstAmount,
  required double? grandTotal,
  BusinessOwner? businessOwner,
  Bank? bank,
  List<double?>? itemAmounts,
  String? businessAddress,
  String? businessGstNumber,
  String? paymentStatus,
  double? paidAmount,
  double? balanceDue,
  bool inferPaymentStatus = true,
}) async {
  final bytes = await buildInvoicePdfBytes(
    invoice: invoice,
    subtotal: subtotal,
    discount: discount,
    gstAmount: gstAmount,
    grandTotal: grandTotal,
    businessOwner: businessOwner,
    bank: bank,
    itemAmounts: itemAmounts,
    businessAddress: businessAddress,
    businessGstNumber: businessGstNumber,
    paymentStatus: paymentStatus,
    paidAmount: paidAmount,
    balanceDue: balanceDue,
    inferPaymentStatus: inferPaymentStatus,
  );
  final output = await getTemporaryDirectory();
  final file = File('${output.path}/invoice_${invoice.id}.pdf');
  await file.writeAsBytes(bytes);
  return file;
}

Future<Uint8List> buildInvoicePdfBytes({
  required Invoice invoice,
  required double? subtotal,
  required double? discount,
  required double? gstAmount,
  required double? grandTotal,
  BusinessOwner? businessOwner,
  Bank? bank,
  List<double?>? itemAmounts,
  String? businessAddress,
  String? businessGstNumber,
  String? paymentStatus,
  double? paidAmount,
  double? balanceDue,
  bool inferPaymentStatus = true,
}) async {
  final logoData = await rootBundle.load(tgSoftLogoAsset);
  final fontData = await rootBundle.load('assets/fonts/Roboto-Regular.ttf');
  final boldFontData = await rootBundle.load(
    'assets/fonts/NotoSansTamil-Bold.ttf',
  );
  final logo = pw.MemoryImage(logoData.buffer.asUint8List());
  final font = pw.Font.ttf(fontData);
  final boldFont = pw.Font.ttf(boldFontData);
  final tamilFont = await TamilPdfFont.load();
  final theme = pw.ThemeData.withFont(base: font, bold: boldFont).copyWith(
    defaultTextStyle: pw.TextStyle(
      font: font,
      fontFallback: [tamilFont],
      fontSize: 9,
    ),
  );

  final paymentMethod = invoice.paymentMethod.trim();
  final resolvedPaidAmount =
      paidAmount ??
      (inferPaymentStatus && grandTotal != null
          ? _paidAmount(paymentMethod, grandTotal)
          : null);
  final resolvedBalanceDue =
      balanceDue ??
      (inferPaymentStatus && grandTotal != null && resolvedPaidAmount != null
          ? (grandTotal - resolvedPaidAmount)
                .clamp(0.0, double.infinity)
                .toDouble()
          : null);
  final resolvedPaymentStatus =
      paymentStatus ??
      (inferPaymentStatus && resolvedBalanceDue != null
          ? resolvedBalanceDue == 0
                ? 'Fully Paid'
                : resolvedPaidAmount == 0
                ? 'Payment Pending'
                : 'Partially Paid'
          : null);
  final itemDiscount = invoice.items.fold<double>(
    0,
    (total, item) => total + item.discount,
  );
  final totalDiscount = discount == null ? null : discount + itemDiscount;
  final businessName = _value(businessOwner?.businessName) ?? 'TGSoft';
  final enteredBy =
      _value(invoice.employeeName) ??
      _value(invoice.salesPerson) ??
      _value(businessOwner?.ownerName) ??
      '—';

  pw.Widget header(pw.Context context) {
    final businessDetails = <String>[
      if (_value(businessOwner?.ownerName) case final owner?) owner,
      if (_value(businessOwner?.mobileNumber) case final phone?) 'Mob: $phone',
      if (_value(businessOwner?.email) case final email?) email,
      if (_value(businessAddress) case final address?) address,
      if (_value(businessGstNumber) case final gstNumber?)
        'GSTIN: $gstNumber',
    ];

    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            pw.SizedBox(
              width: 58,
              height: 58,
              child: pw.Image(logo, fit: pw.BoxFit.contain),
            ),
            pw.SizedBox(width: 14),
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    businessName,
                    style: pw.TextStyle(
                      fontSize: 17,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  for (final detail in businessDetails)
                    pw.Text(detail, style: const pw.TextStyle(fontSize: 8)),
                ],
              ),
            ),
            pw.SizedBox(width: 12),
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Text(
                  'BILL',
                  style: pw.TextStyle(
                    fontSize: 12,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.SizedBox(height: 3),
                pw.Text(invoice.invoiceNumber),
                pw.Text(DateFormat('d MMM yyyy, h:mm a').format(invoice.date)),
              ],
            ),
          ],
        ),
        pw.SizedBox(height: 16),
        pw.Divider(color: PdfColors.grey400, thickness: 0.7),
      ],
    );
  }

  final invoiceDetails = _invoiceDetails(invoice);

  final pdf = pw.Document();
  pdf.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(40, 28, 40, 34),
      theme: theme,
      maxPages: 100,
      header: header,
      footer: (context) => pw.Row(
        children: [
          pw.Expanded(
            child: pw.Center(
              child: context.pageNumber == context.pagesCount
                  ? pw.Text(
                      'Thank you for your business!',
                      style: const pw.TextStyle(fontSize: 8),
                    )
                  : pw.SizedBox(),
            ),
          ),
          pw.Text(
            'Page ${context.pageNumber} of ${context.pagesCount}',
            style: const pw.TextStyle(fontSize: 7, color: PdfColors.grey700),
          ),
        ],
      ),
      build: (context) => [
        pw.SizedBox(height: 4),
        pw.Text(
          'Bill to: ${invoice.customerName}',
          style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10),
        ),
        if (_value(invoice.customerAddress) case final address?)
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 2),
            child: pw.Text(address),
          ),
        pw.Padding(
          padding: const pw.EdgeInsets.only(top: 2),
          child: pw.Text('Phone: ${invoice.customerPhone}'),
        ),
        pw.Padding(
          padding: const pw.EdgeInsets.only(top: 2),
          child: pw.Text('Entered by: $enteredBy'),
        ),
        if (invoiceDetails.isNotEmpty) ...[
          pw.SizedBox(height: 8),
          pw.Container(
            width: double.infinity,
            padding: const pw.EdgeInsets.all(7),
            color: PdfColors.grey100,
            child: pw.Wrap(
              spacing: 16,
              runSpacing: 4,
              children: invoiceDetails
                  .map(
                    (detail) =>
                        pw.Text(detail, style: const pw.TextStyle(fontSize: 8)),
                  )
                  .toList(),
            ),
          ),
        ],
        pw.SizedBox(height: 14),
        _itemsTable(invoice.items, itemAmounts: itemAmounts),
        pw.SizedBox(height: 14),
        _summary(
          subtotal: subtotal,
          discount: totalDiscount,
          gstAmount: gstAmount,
          grandTotal: grandTotal,
          paymentMethod: paymentMethod,
          paidAmount: resolvedPaidAmount,
          balanceDue: resolvedBalanceDue,
          paymentStatus: resolvedPaymentStatus,
        ),
        if (bank != null) ...[pw.SizedBox(height: 12), _bankDetails(bank)],
        if (_value(invoice.notes) case final notes?) ...[
          pw.SizedBox(height: 10),
          pw.Text('Notes: $notes', style: const pw.TextStyle(fontSize: 8)),
        ],
      ],
    ),
  );

  return pdf.save();
}

double _paidAmount(String paymentMethod, double total) {
  switch (paymentMethod.toLowerCase()) {
    case 'cash':
    case 'card':
    case 'upi':
      return total;
    default:
      return 0;
  }
}

List<String> _invoiceDetails(Invoice invoice) {
  final details = <String>[];
  void add(String label, String? value) {
    final text = _value(value);
    if (text != null) details.add('$label: $text');
  }

  if (invoice.billType?.name == 'b2b') {
    add('GSTIN', invoice.gstNumber);
    add('PAN', invoice.panNumber);
    add('Order No.', invoice.orderNumber);
    add(
      'Order Date',
      invoice.orderDate == null
          ? null
          : DateFormat('dd MMM yyyy').format(invoice.orderDate!),
    );
    add('D.C. No.', invoice.dcNumber);
    add(
      'D.C. Date',
      invoice.dcDate == null
          ? null
          : DateFormat('dd MMM yyyy').format(invoice.dcDate!),
    );
    add('L.R. No.', invoice.lrNumber);
    add(
      'L.R. Date',
      invoice.lrDate == null
          ? null
          : DateFormat('dd MMM yyyy').format(invoice.lrDate!),
    );
    add(
      'Due Date',
      invoice.dueDate == null
          ? null
          : DateFormat('dd MMM yyyy').format(invoice.dueDate!),
    );
    add('Transport', invoice.transport);
    add('Vehicle No.', invoice.vehicleNumber);
    add('Total Boxes', invoice.totalBoxes);
  } else {
    add('Type', invoice.type);
    add('Kids Name', invoice.kidsName);
    add(
      'Kids Date of Birth',
      invoice.kidsDob == null
          ? null
          : DateFormat('dd MMM yyyy').format(invoice.kidsDob!),
    );
  }

  add(
    'Delivery Date',
    invoice.deliveryDate == null
        ? null
        : DateFormat('dd MMM yyyy').format(invoice.deliveryDate!),
  );
  return details;
}

pw.Widget _itemsTable(
  List<InvoiceItem> items, {
  List<double?>? itemAmounts,
}) {
  pw.Widget cell(
    String text, {
    pw.Alignment alignment = pw.Alignment.centerLeft,
    bool isHeader = false,
  }) {
    return pw.Container(
      alignment: alignment,
      padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 6),
      child: pw.Text(
        text,
        style: pw.TextStyle(
          fontSize: isHeader ? 8 : 8.5,
          fontWeight: isHeader ? pw.FontWeight.bold : pw.FontWeight.normal,
        ),
      ),
    );
  }

  return pw.Table(
    border: pw.TableBorder(
      top: const pw.BorderSide(color: PdfColors.grey400, width: 0.6),
      bottom: const pw.BorderSide(color: PdfColors.grey400, width: 0.6),
      horizontalInside: const pw.BorderSide(
        color: PdfColors.grey300,
        width: 0.4,
      ),
    ),
    columnWidths: const {
      0: pw.FlexColumnWidth(5.2),
      1: pw.FlexColumnWidth(0.8),
      2: pw.FlexColumnWidth(1.45),
      3: pw.FlexColumnWidth(1.25),
      4: pw.FlexColumnWidth(1.65),
    },
    children: [
      pw.TableRow(
        repeat: true,
        decoration: const pw.BoxDecoration(color: PdfColors.grey100),
        children: [
          cell('ITEM', isHeader: true),
          cell('QTY', alignment: pw.Alignment.centerRight, isHeader: true),
          cell('PRICE', alignment: pw.Alignment.centerRight, isHeader: true),
          cell('DISC.', alignment: pw.Alignment.centerRight, isHeader: true),
          cell('AMOUNT', alignment: pw.Alignment.centerRight, isHeader: true),
        ],
      ),
      for (var index = 0; index < items.length; index++)
        pw.TableRow(
          verticalAlignment: pw.TableCellVerticalAlignment.middle,
          children: [
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(
                horizontal: 5,
                vertical: 6,
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(items[index].productName),
                  if (_value(items[index].product.hsnCode) case final hsn?)
                    pw.Text(
                      'HSN/SAC: $hsn',
                      style: const pw.TextStyle(
                        fontSize: 7,
                        color: PdfColors.grey700,
                      ),
                    ),
                ],
              ),
            ),
            cell(
              '${items[index].quantity}',
              alignment: pw.Alignment.centerRight,
            ),
            cell(
              _currency(items[index].sellingPrice),
              alignment: pw.Alignment.centerRight,
            ),
            cell(
              _currency(items[index].discount),
              alignment: pw.Alignment.centerRight,
            ),
            cell(
              itemAmounts == null
                  ? _currency(items[index].total)
                  : index < itemAmounts.length && itemAmounts[index] != null
                  ? _currency(itemAmounts[index]!)
                  : '—',
              alignment: pw.Alignment.centerRight,
            ),
          ],
        ),
    ],
  );
}

pw.Widget _summary({
  required double? subtotal,
  required double? discount,
  required double? gstAmount,
  required double? grandTotal,
  required String paymentMethod,
  required double? paidAmount,
  required double? balanceDue,
  required String? paymentStatus,
}) {
  pw.Widget row(String label, double value, {bool emphasize = false}) {
    final style = pw.TextStyle(
      fontSize: emphasize ? 10 : 8.5,
      fontWeight: emphasize ? pw.FontWeight.bold : pw.FontWeight.normal,
    );
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 2),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(label, style: style),
          pw.Text(_currency(value), style: style),
        ],
      ),
    );
  }

  return pw.Row(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      if (paymentStatus != null)
        pw.Expanded(
          child: pw.Padding(
            padding: const pw.EdgeInsets.only(top: 5, right: 12),
            child: pw.Text(
              'Note: $paymentStatus',
              style: pw.TextStyle(
                fontSize: 8.5,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
          ),
        ),
      pw.SizedBox(
        width: 210,
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            if (subtotal != null) row('Subtotal', subtotal),
            if (discount != null && discount > 0) row('Discount', discount),
            if (gstAmount != null && gstAmount > 0)
              row('GST / Tax', gstAmount),
            pw.Divider(color: PdfColors.grey400, thickness: 0.6),
            if (grandTotal != null)
              row('TOTAL', grandTotal, emphasize: true),
            if (paidAmount != null) row('Paid ($paymentMethod)', paidAmount),
            if (balanceDue != null)
              row('Balance Due', balanceDue, emphasize: true),
          ],
        ),
      ),
    ],
  );
}

pw.Widget _bankDetails(Bank bank) {
  final details = <String>[
    if (_value(bank.holderName) case final value?) 'Account holder: $value',
    if (_value(bank.bankName) case final value?) 'Bank: $value',
    if (_value(bank.accountNumber) case final value?) 'A/C: $value',
    if (_value(bank.branchName) case final value?) 'Branch: $value',
    if (_value(bank.ifscCode) case final value?) 'IFSC: $value',
  ];
  if (details.isEmpty) return pw.SizedBox();

  return pw.Container(
    width: double.infinity,
    padding: const pw.EdgeInsets.all(7),
    decoration: pw.BoxDecoration(
      border: pw.Border.all(color: PdfColors.grey300, width: 0.5),
    ),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(
          'Bank Details',
          style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold),
        ),
        pw.SizedBox(height: 3),
        pw.Wrap(
          spacing: 14,
          runSpacing: 3,
          children: details
              .map(
                (detail) =>
                    pw.Text(detail, style: const pw.TextStyle(fontSize: 7.5)),
              )
              .toList(),
        ),
      ],
    ),
  );
}

String? _value(String? value) {
  final trimmed = value?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

String _currency(double value) => 'Rs. ${value.toStringAsFixed(2)}';
