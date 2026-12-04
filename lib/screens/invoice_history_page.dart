import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:tgsoft/models/bank.dart';
import 'package:tgsoft/models/business_owner.dart';
import 'package:tgsoft/models/invoice_history_record.dart';
import 'package:tgsoft/providers/bank_provider.dart';
import 'package:tgsoft/screens/invoice_history_details_page.dart';
import 'package:tgsoft/services/invoice_history_pdf_service.dart';
import 'package:tgsoft/themeData/colors.dart';
import 'package:tgsoft/widgets/global_loading_animation.dart';

class InvoiceHistoryPage extends StatefulWidget {
  const InvoiceHistoryPage({
    super.key,
    required this.shopId,
    this.businessOwner,
  });

  final String shopId;
  final BusinessOwner? businessOwner;

  @override
  State<InvoiceHistoryPage> createState() => _InvoiceHistoryPageState();
}

class _InvoiceHistoryPageState extends State<InvoiceHistoryPage> {
  List<InvoiceHistoryRecord> _records = const [];
  Map<String, dynamic>? _businessData;
  String? _businessDataError;
  String? _loadError;
  bool _isLoading = true;
  bool _hasLoaded = false;
  final Set<String> _busyInvoiceIds = {};

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  Future<void> _loadHistory() async {
    if (!_hasLoaded && mounted) {
      setState(() {
        _isLoading = true;
        _loadError = null;
      });
    }

    try {
      final invoiceSnapshot = await FirebaseFirestore.instance
          .collection('invoices')
          .where('shopId', isEqualTo: widget.shopId)
          .get();
      final records =
          invoiceSnapshot.docs.map(InvoiceHistoryRecord.fromFirestore).toList()
            ..sort((left, right) {
              final leftDate = left.date;
              final rightDate = right.date;
              if (leftDate == null) return rightDate == null ? 0 : 1;
              if (rightDate == null) return -1;
              return rightDate.compareTo(leftDate);
            });

      Map<String, dynamic>? businessData;
      String? businessDataError;
      try {
        final businessSnapshot = await FirebaseFirestore.instance
            .collection('business_owners')
            .doc(widget.shopId)
            .get();
        businessData = businessSnapshot.data();
      } catch (error) {
        businessDataError = error.toString();
      }

      if (!mounted) return;
      setState(() {
        _records = records;
        _businessData = businessData;
        _businessDataError = businessDataError;
        _loadError = null;
        _isLoading = false;
        _hasLoaded = true;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _loadError = _hasLoaded ? null : error.toString();
      });
      if (_hasLoaded) {
        _showMessage('Unable to refresh invoices: $error');
      }
    }
  }

  Future<void> _openDetails(InvoiceHistoryRecord record) async {
    final bank = _bankFor(record);
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => InvoiceHistoryDetailsPage(
          record: record,
          businessOwner: widget.businessOwner,
          businessData: _businessData,
          bank: bank,
        ),
      ),
    );
  }

  Bank? _bankFor(InvoiceHistoryRecord record) {
    final bankId = record.invoice.selectedBankId;
    if (bankId == null || bankId.isEmpty) return null;
    for (final bank in context.read<BankProvider>().banks) {
      if (bank.id == bankId) return bank;
    }
    return null;
  }

  Future<void> _shareInvoice(InvoiceHistoryRecord record) async {
    if (!_busyInvoiceIds.add(record.documentId)) return;
    setState(() {});
    try {
      final message = await shareInvoiceHistoryPdf(
        context,
        record: record,
        businessOwner: widget.businessOwner,
        businessData: _businessData,
        bank: _bankFor(record),
      );
      if (message != null) _showMessage(message);
    } catch (error) {
      _showMessage('Unable to share this invoice PDF: $error');
    } finally {
      if (mounted) {
        setState(() => _busyInvoiceIds.remove(record.documentId));
      }
    }
  }

  Future<void> _downloadInvoice(InvoiceHistoryRecord record) async {
    if (!_busyInvoiceIds.add(record.documentId)) return;
    setState(() {});
    try {
      final saved = await downloadInvoiceHistoryPdf(
        record: record,
        businessOwner: widget.businessOwner,
        businessData: _businessData,
        bank: _bankFor(record),
      );
      _showMessage(
        saved
            ? 'Invoice saved as ${invoiceHistoryFileName(record)}.'
            : 'Invoice download was cancelled.',
      );
    } catch (error) {
      _showMessage('Unable to download this invoice PDF: $error');
    } finally {
      if (mounted) {
        setState(() => _busyInvoiceIds.remove(record.documentId));
      }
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
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: const Text('Invoice History'),
        centerTitle: true,
        flexibleSpace: AppbarWidget(),
        actions: [
          IconButton(
            tooltip: 'Refresh invoices',
            onPressed: _isLoading ? null : _loadHistory,
            icon: _isLoading
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: GlobalLoadingAnimation(
                      color: Colors.white,
                      strokeWidth: 2,
                    ),
                  )
                : const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _isLoading && !_hasLoaded
          ? const Center(child: GlobalLoadingAnimation())
          : _loadError != null
          ? _buildErrorState()
          : Column(
              children: [
                if (_businessDataError != null)
                  MaterialBanner(
                    content: const Text(
                      'Some saved business profile details could not be loaded.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => setState(() {
                          _businessDataError = null;
                        }),
                        child: const Text('Dismiss'),
                      ),
                    ],
                  ),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: _loadHistory,
                    child: _records.isEmpty
                        ? ListView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            children: const [
                              SizedBox(height: 180),
                              Icon(
                                Icons.receipt_long_outlined,
                                size: 52,
                                color: AppColors.brand400,
                              ),
                              SizedBox(height: 12),
                              Center(child: Text('No saved invoices yet.')),
                            ],
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.all(16),
                            physics: const AlwaysScrollableScrollPhysics(),
                            itemCount: _records.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 12),
                            itemBuilder: (context, index) =>
                                _buildInvoiceCard(_records[index]),
                          ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildErrorState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off_outlined, size: 48, color: Colors.red),
            const SizedBox(height: 12),
            const Text(
              'Unable to load invoice history.',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(
              _loadError!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.black54),
            ),
            const SizedBox(height: 12),
            ElevatedButton.icon(
              onPressed: _loadHistory,
              icon: const Icon(Icons.refresh),
              label: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInvoiceCard(InvoiceHistoryRecord record) {
    final isBusy = _busyInvoiceIds.contains(record.documentId);
    final invoice = record.invoice;
    final dateText = record.date == null
        ? 'Date not recorded'
        : DateFormat('dd MMM yyyy, hh:mm a').format(record.date!);
    final totalText = record.grandTotal == null
        ? 'Total not recorded'
        : '₹${record.grandTotal!.toStringAsFixed(2)}';

    return Card(
      elevation: 2,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: AppColors.brand200),
      ),
      child: Column(
        children: [
          InkWell(
            onTap: () => _openDetails(record),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          invoice.customerName.isEmpty
                              ? 'Customer not recorded'
                              : invoice.customerName,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        totalText,
                        style: const TextStyle(
                          color: AppColors.brand700,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text('Invoice: ${invoice.invoiceNumber}'),
                  const SizedBox(height: 3),
                  Text(dateText, style: const TextStyle(color: Colors.black54)),
                  const SizedBox(height: 3),
                  Text(
                    [
                      if (invoice.invoiceType.isNotEmpty)
                        invoice.invoiceType.toUpperCase(),
                      if (invoice.paymentMethod.isNotEmpty)
                        invoice.paymentMethod,
                      if (record.paymentStatus != null) record.paymentStatus!,
                    ].join(' · '),
                    style: const TextStyle(color: Colors.black54),
                  ),
                ],
              ),
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Row(
              children: [
                Expanded(
                  child: TextButton.icon(
                    onPressed: isBusy ? null : () => _shareInvoice(record),
                    icon: isBusy
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: GlobalLoadingAnimation(strokeWidth: 2),
                          )
                        : const Icon(Icons.share_outlined),
                    label: const Text('Share Invoice'),
                  ),
                ),
                Expanded(
                  child: TextButton.icon(
                    onPressed: isBusy ? null : () => _downloadInvoice(record),
                    icon: const Icon(Icons.download_outlined),
                    label: const Text('Download'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
