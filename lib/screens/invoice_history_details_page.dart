import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:tgsoft/models/bank.dart';
import 'package:tgsoft/models/business_owner.dart';
import 'package:tgsoft/models/invoice_history_record.dart';
import 'package:tgsoft/services/invoice_history_pdf_service.dart';
import 'package:tgsoft/themeData/colors.dart';
import 'package:tgsoft/widgets/global_loading_animation.dart';

class InvoiceHistoryDetailsPage extends StatefulWidget {
  const InvoiceHistoryDetailsPage({
    super.key,
    required this.record,
    required this.businessData,
    this.businessOwner,
    this.bank,
  });

  final InvoiceHistoryRecord record;
  final BusinessOwner? businessOwner;
  final Map<String, dynamic>? businessData;
  final Bank? bank;

  @override
  State<InvoiceHistoryDetailsPage> createState() =>
      _InvoiceHistoryDetailsPageState();
}

class _InvoiceHistoryDetailsPageState extends State<InvoiceHistoryDetailsPage> {
  bool _isSharing = false;
  bool _isDownloading = false;

  Future<void> _shareInvoice() async {
    if (_isSharing || _isDownloading) return;
    setState(() => _isSharing = true);
    try {
      final message = await shareInvoiceHistoryPdf(
        context,
        record: widget.record,
        businessOwner: widget.businessOwner,
        businessData: widget.businessData,
        bank: widget.bank,
      );
      if (message != null) _showMessage(message);
    } catch (error) {
      _showMessage('Unable to share this invoice PDF: $error');
    } finally {
      if (mounted) setState(() => _isSharing = false);
    }
  }

  Future<void> _downloadInvoice() async {
    if (_isSharing || _isDownloading) return;
    setState(() => _isDownloading = true);
    try {
      final saved = await downloadInvoiceHistoryPdf(
        record: widget.record,
        businessOwner: widget.businessOwner,
        businessData: widget.businessData,
        bank: widget.bank,
      );
      _showMessage(
        saved
            ? 'Invoice saved as ${invoiceHistoryFileName(widget.record)}.'
            : 'Invoice download was cancelled.',
      );
    } catch (error) {
      _showMessage('Unable to download this invoice PDF: $error');
    } finally {
      if (mounted) setState(() => _isDownloading = false);
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 4)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final record = widget.record;
    final invoice = record.invoice;
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: Text('Invoice ${invoice.invoiceNumber}'),
        centerTitle: true,
        flexibleSpace: AppbarWidget(),
        actions: [
          IconButton(
            tooltip: 'Share Invoice PDF',
            onPressed: _isSharing || _isDownloading ? null : _shareInvoice,
            icon: _isSharing
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: GlobalLoadingAnimation(
                      color: Colors.white,
                      strokeWidth: 2,
                    ),
                  )
                : const Icon(Icons.share_outlined),
          ),
          IconButton(
            tooltip: 'Download Invoice PDF',
            onPressed: _isSharing || _isDownloading ? null : _downloadInvoice,
            icon: _isDownloading
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: GlobalLoadingAnimation(
                      color: Colors.white,
                      strokeWidth: 2,
                    ),
                  )
                : const Icon(Icons.download_outlined),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _businessCard(),
          const SizedBox(height: 12),
          _invoiceCard(),
          const SizedBox(height: 12),
          _customerCard(),
          if (invoice.billType == null || invoice.billType!.name == 'b2b') ...[
            const SizedBox(height: 12),
            _businessInvoiceFieldsCard(),
          ] else if (invoice.type != null || invoice.kidsName != null) ...[
            const SizedBox(height: 12),
            _optionalFieldsCard('Invoice Details', [
              _row('Type', invoice.type),
              _row('Child name', invoice.kidsName),
              _row('Child date of birth', _formatDate(invoice.kidsDob)),
            ]),
          ],
          const SizedBox(height: 12),
          _itemsCard(),
          const SizedBox(height: 12),
          _totalsCard(),
          const SizedBox(height: 12),
          _paymentCard(),
        ],
      ),
    );
  }

  Widget _businessCard() {
    final owner = widget.businessOwner;
    final businessName =
        _firstText(widget.businessData, const [
          'businessName',
          'shopName',
          'name',
        ]) ??
        owner?.businessName ??
        'TGSoft';
    final businessAddress = _firstText(widget.businessData, const [
      'businessAddress',
      'address',
      'ownerAddress',
    ]);
    final businessGst = _firstText(widget.businessData, const [
      'gstNumber',
      'gstin',
      'gstNo',
    ]);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Image.asset(
              'assets/logo/tg logo.jpeg',
              width: 64,
              height: 64,
              fit: BoxFit.contain,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    businessName,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: AppColors.brand700,
                    ),
                  ),
                  _lineIfPresent(businessAddress),
                  _lineIfPresent(owner?.ownerName),
                  _lineIfPresent(owner?.mobileNumber),
                  _lineIfPresent(owner?.email),
                  if (businessGst != null)
                    _lineIfPresent('GSTIN: $businessGst'),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _invoiceCard() {
    final invoice = widget.record.invoice;
    return _sectionCard('Invoice', [
      _row('Invoice / receipt number', invoice.invoiceNumber),
      _row('Type', invoice.invoiceType.isEmpty ? null : invoice.invoiceType),
      _row('Date and time', _formatDateTime(widget.record.date)),
      _row('Delivery date', _formatDate(invoice.deliveryDate)),
      _row('Entered by', invoice.employeeName ?? invoice.salesPerson),
    ]);
  }

  Widget _customerCard() {
    final invoice = widget.record.invoice;
    return _sectionCard('Customer', [
      _row('Name', invoice.customerName),
      _row('Phone', invoice.customerPhone),
      _row('Email', invoice.customerEmail),
      _row('Address', invoice.customerAddress),
    ]);
  }

  Widget _businessInvoiceFieldsCard() {
    final invoice = widget.record.invoice;
    final bank = widget.bank;
    return _sectionCard('Business Invoice Details', [
      _row('GSTIN', invoice.gstNumber),
      _row('PAN', invoice.panNumber),
      _row('Order number', invoice.orderNumber),
      _row('Order date', _formatDate(invoice.orderDate)),
      _row('DC number', invoice.dcNumber),
      _row('DC date', _formatDate(invoice.dcDate)),
      _row('LR number', invoice.lrNumber),
      _row('LR date', _formatDate(invoice.lrDate)),
      _row('Due date', _formatDate(invoice.dueDate)),
      _row('Transport', invoice.transport),
      _row('Vehicle number', invoice.vehicleNumber),
      _row('Total boxes', invoice.totalBoxes),
      if (bank != null) ...[
        _row('Bank', bank.bankName),
        _row('Account holder', bank.holderName),
        _row('Account number', bank.accountNumber),
        _row('IFSC', bank.ifscCode),
        _row('Branch', bank.branchName),
      ],
    ]);
  }

  Widget _itemsCard() {
    final record = widget.record;
    final invoice = record.invoice;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Items',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),
            if (invoice.items.isEmpty)
              const Text('No saved item details.')
            else
              for (var index = 0; index < invoice.items.length; index++) ...[
                if (index > 0) const Divider(height: 20),
                _itemDetails(index),
              ],
          ],
        ),
      ),
    );
  }

  Widget _itemDetails(int index) {
    final item = widget.record.invoice.items[index];
    final savedAmount = index < widget.record.itemAmounts.length
        ? widget.record.itemAmounts[index]
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          item.productName,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        _row('Quantity', item.quantity == 0 ? null : item.quantity.toString()),
        _row('Unit price', _currency(item.sellingPrice)),
        _row('Discount', item.discount == 0 ? null : _currency(item.discount)),
        _row('Item amount', _currency(savedAmount)),
      ],
    );
  }

  Widget _totalsCard() {
    final record = widget.record;
    return _sectionCard('Bill Summary', [
      _row(
        'Subtotal before discount',
        _currency(record.actualTotal ?? record.subtotal),
      ),
      _row('Discount', _currency(record.discount)),
      _row('GST / tax (saved)', _currency(record.gstAmount)),
      _row('Final total', _currency(record.grandTotal), emphasize: true),
      if (record.paymentStatus != null)
        _row('Payment status', record.paymentStatus),
    ]);
  }

  Widget _paymentCard() {
    final invoice = widget.record.invoice;
    final details = widget.record.paymentDetails;
    final rows = <Widget>[
      _row('Method', invoice.paymentMethod),
      for (final entry in details.entries)
        if (entry.key.toLowerCase() != 'method')
          _row(_humanize(entry.key), _displayValue(entry.value)),
      _row('Notes', invoice.notes),
    ];
    return _optionalFieldsCard('Payment and Notes', rows);
  }

  Widget _sectionCard(String title, List<Widget> rows) {
    final visibleRows = rows.where((row) => row is! SizedBox).toList();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            if (visibleRows.isEmpty)
              const Text('No additional saved details.')
            else
              ...visibleRows,
          ],
        ),
      ),
    );
  }

  Widget _optionalFieldsCard(String title, List<Widget> rows) =>
      _sectionCard(title, rows);

  Widget _row(String label, String? value, {bool emphasize = false}) {
    if (value == null || value.trim().isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(label, style: const TextStyle(color: Colors.black54)),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontWeight: emphasize ? FontWeight.bold : FontWeight.normal,
                color: emphasize ? AppColors.brand700 : Colors.black87,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _lineIfPresent(String? value) {
    if (value == null || value.trim().isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Text(value, style: const TextStyle(color: Colors.black54)),
    );
  }

  String? _formatDate(DateTime? date) =>
      date == null ? null : DateFormat('dd MMM yyyy').format(date);

  String? _formatDateTime(DateTime? date) =>
      date == null ? null : DateFormat('dd MMM yyyy, hh:mm a').format(date);

  String? _currency(double? value) =>
      value == null ? null : '₹${value.toStringAsFixed(2)}';

  String? _firstText(Map<String, dynamic>? data, List<String> keys) {
    if (data == null) return null;
    for (final key in keys) {
      final value = data[key];
      if (value is String && value.trim().isNotEmpty) return value.trim();
    }
    return null;
  }

  String? _displayValue(dynamic value) {
    if (value == null) return null;
    if (value is String && value.trim().isEmpty) return null;
    if (value is DateTime) return _formatDateTime(value);
    if (value is num) return value.toString();
    if (value is bool) return value ? 'Yes' : 'No';
    return value is String ? value : null;
  }

  String _humanize(String value) => value
      .replaceAllMapped(RegExp(r'([A-Z])'), (match) => ' ${match[1]}')
      .replaceAll('_', ' ')
      .trim()
      .replaceFirstMapped(
        RegExp(r'^[a-z]'),
        (match) => match[0]!.toUpperCase(),
      );
}
