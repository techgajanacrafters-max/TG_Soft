import 'dart:io';

import 'package:tgsoft/models/bank.dart';
import 'package:tgsoft/models/business_owner.dart';
import 'package:tgsoft/models/invoice.dart';

import 'invoice_pdf_generator.dart';

Future<File> generateB2BPdf(
  Invoice invoice,
  Bank bank,
  double subtotal,
  double discount,
  double gstAmount,
  double grandTotal, {
  BusinessOwner? businessOwner,
}) {
  return generateInvoicePdf(
    invoice: invoice,
    subtotal: subtotal,
    discount: discount,
    gstAmount: gstAmount,
    grandTotal: grandTotal,
    businessOwner: businessOwner,
    bank: bank,
  );
}
