// invoice_detail_page.dart
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import 'dart:typed_data';

import 'package:provider/provider.dart';
import 'package:printing/printing.dart';

import '../providers/inventory_provider.dart';
import '../themeData/colors.dart';
import 'package:tgsoft/widgets/global_loading_animation.dart';

class InvoiceDetailPage extends StatefulWidget {
  final String invoiceId;
  final String invoiceType; // "B2B" or "B2C"

  const InvoiceDetailPage({
    super.key,
    required this.invoiceId,
    required this.invoiceType,
  });

  @override
  State<InvoiceDetailPage> createState() => _InvoiceDetailPageState();
}

class _InvoiceDetailPageState extends State<InvoiceDetailPage> {
  Map<String, dynamic>? _invoiceData;
  bool _isLoading = true;
  bool _isEditing = false;

  // Form controllers for editing
  late TextEditingController _customerNameController;
  late TextEditingController _customerPhoneController;
  late TextEditingController _customerAddressController;
  late TextEditingController _discountController;
  late TextEditingController _notesController;

  // B2B specific
  late TextEditingController _gstNumberController;
  late TextEditingController _panNumberController;
  late TextEditingController _orderNumberController;
  late TextEditingController _dcNumberController;
  late TextEditingController _lrNumberController;
  late TextEditingController _vehicleNumberController;
  late TextEditingController _totalBoxesController;
  late TextEditingController _transportController;

  DateTime? _orderDate;
  DateTime? _dcDate;
  DateTime? _lrDate;
  DateTime? _dueDate;

  @override
  void initState() {
    super.initState();
    _loadInvoiceData();
  }

  @override
  void dispose() {
    _customerNameController.dispose();
    _customerPhoneController.dispose();
    _customerAddressController.dispose();
    _discountController.dispose();
    _notesController.dispose();
    _gstNumberController.dispose();
    _panNumberController.dispose();
    _orderNumberController.dispose();
    _dcNumberController.dispose();
    _lrNumberController.dispose();
    _vehicleNumberController.dispose();
    _totalBoxesController.dispose();
    _transportController.dispose();
    super.dispose();
  }

  Future<void> _loadInvoiceData() async {
    try {
      final doc = await FirebaseFirestore.instance
          .collection('invoices')
          .doc(widget.invoiceId)
          .get();

      if (doc.exists) {
        setState(() {
          _invoiceData = doc.data();
          _isLoading = false;
        });
        _initializeControllers();
      } else {
        setState(() {
          _isLoading = false;
        });
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text("Invoice not found")));
      }
    } catch (e) {
      setState(() {
        _isLoading = false;
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text("Error loading invoice: $e")));
    }
  }

  void _initializeControllers() {
    _customerNameController = TextEditingController(
      text: _invoiceData?['customerName'],
    );
    _customerPhoneController = TextEditingController(
      text: _invoiceData?['customerPhone'],
    );
    _customerAddressController = TextEditingController(
      text: _invoiceData?['customerAddress'] ?? '',
    );
    _discountController = TextEditingController(
      text: (_invoiceData?['discount'] ?? 0).toString(),
    );
    _notesController = TextEditingController(
      text: _invoiceData?['notes'] ?? '',
    );

    if (widget.invoiceType == "B2B") {
      _gstNumberController = TextEditingController(
        text: _invoiceData?['gstNumber'] ?? '',
      );
      _panNumberController = TextEditingController(
        text: _invoiceData?['panNumber'] ?? '',
      );
      _orderNumberController = TextEditingController(
        text: _invoiceData?['orderNumber'] ?? '',
      );
      _dcNumberController = TextEditingController(
        text: _invoiceData?['dcNumber'] ?? '',
      );
      _lrNumberController = TextEditingController(
        text: _invoiceData?['lrNumber'] ?? '',
      );
      _vehicleNumberController = TextEditingController(
        text: _invoiceData?['vehicleNumber'] ?? '',
      );
      _totalBoxesController = TextEditingController(
        text: _invoiceData?['totalBoxes'] ?? '',
      );
      _transportController = TextEditingController(
        text: _invoiceData?['transport'] ?? '',
      );

      if (_invoiceData?['orderDate'] != null) {
        _orderDate = (_invoiceData!['orderDate'] as Timestamp).toDate();
      }
      if (_invoiceData?['dcDate'] != null) {
        _dcDate = (_invoiceData!['dcDate'] as Timestamp).toDate();
      }
      if (_invoiceData?['lrDate'] != null) {
        _lrDate = (_invoiceData!['lrDate'] as Timestamp).toDate();
      }
      if (_invoiceData?['dueDate'] != null) {
        _dueDate = (_invoiceData!['dueDate'] as Timestamp).toDate();
      }
    }
  }

  String _formatDate(DateTime date) {
    return "${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}";
  }

  Future<void> _saveChanges() async {
    final provider = Provider.of<InventoryProvider>(context, listen: false);

    Map<String, dynamic> updatedData = {
      'customerName': _customerNameController.text,
      'customerPhone': _customerPhoneController.text,
      'customerAddress': _customerAddressController.text,
      'discount': double.tryParse(_discountController.text) ?? 0,
      'notes': _notesController.text,
    };

    // Recalculate grand total based on items
    final items = _invoiceData?['items'] as List? ?? [];
    double subtotal = 0;
    for (var item in items) {
      subtotal += (item['price'] ?? 0) * (item['quantity'] ?? 0);
    }

    double discount = double.tryParse(_discountController.text) ?? 0;
    double gst = (_invoiceData?['gst'] ?? 0).toDouble();
    double gstAmount = subtotal * (gst / 100);
    double grandTotal = subtotal + gstAmount - discount;

    updatedData['grandTotal'] = grandTotal;
    updatedData['subtotal'] = subtotal;

    if (widget.invoiceType == "B2B") {
      updatedData.addAll({
        'gstNumber': _gstNumberController.text,
        'panNumber': _panNumberController.text,
        'orderNumber': _orderNumberController.text,
        'dcNumber': _dcNumberController.text,
        'lrNumber': _lrNumberController.text,
        'vehicleNumber': _vehicleNumberController.text,
        'totalBoxes': _totalBoxesController.text,
        'transport': _transportController.text,
        'orderDate': _orderDate != null
            ? Timestamp.fromDate(_orderDate!)
            : null,
        'dcDate': _dcDate != null ? Timestamp.fromDate(_dcDate!) : null,
        'lrDate': _lrDate != null ? Timestamp.fromDate(_lrDate!) : null,
        'dueDate': _dueDate != null ? Timestamp.fromDate(_dueDate!) : null,
      });
    }

    try {
      await provider.updateInvoice(widget.invoiceId, updatedData);
      setState(() {
        _isEditing = false;
        _invoiceData?.addAll(updatedData);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Invoice updated successfully")),
      );
    } catch (e) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text("Error updating invoice: $e")));
    }
  }

  Future<void> _deleteInvoice() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("Delete Invoice"),
        content: const Text(
          "Are you sure you want to delete this invoice? This action cannot be undone.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text("Cancel"),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: AppColors.error),
            child: const Text("Delete"),
          ),
        ],
      ),
    );

    if (confirm == true) {
      final provider = Provider.of<InventoryProvider>(context, listen: false);
      try {
        await provider.deleteInvoice(widget.invoiceId);
        if (mounted) {
          Navigator.pop(context, true); // Return true to indicate deletion
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text("Invoice deleted successfully")),
          );
        }
      } catch (e) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text("Error deleting invoice: $e")));
      }
    }
  }

  Future<Uint8List> _loadPdfFromUrl(String url) async {
    final response = await http.get(Uri.parse(url));
    return response.bodyBytes;
  }

  Future<void> _downloadPdf() async {
    final pdfUrl = _invoiceData?['pdfUrl'];
    if (pdfUrl != null && pdfUrl is String && pdfUrl.isNotEmpty) {
      try {
        // Show loading indicator
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text("Downloading PDF...")));

        final pdfBytes = await _loadPdfFromUrl(pdfUrl);

        await Printing.sharePdf(
          bytes: pdfBytes,
          filename: "invoice_${widget.invoiceId}.pdf",
        );
      } catch (e) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Error downloading PDF: ${e.toString()}")),
        );
      }
    } else {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text("PDF URL not available")));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(body: Center(child: GlobalLoadingAnimation()));
    }

    if (_invoiceData == null) {
      return Scaffold(
        appBar: AppBar(title: const Text("Invoice Not Found")),
        body: const Center(child: Text("Invoice not found")),
      );
    }

    final items = _invoiceData!['items'] as List? ?? [];

    final subtotal = _invoiceData!['subtotal'] ?? 0.0;
    final gst = _invoiceData!['gst'] ?? 0.0;
    final gstAmount = gst;
    final discount = _invoiceData!['discount'] ?? 0.0;
    final grandTotal = _invoiceData!['grandTotal'] ?? 0.0;

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? "Edit Invoice" : "Invoice Details"),
        centerTitle: true,
        flexibleSpace: AppbarWidget(),
        actions: [
          if (!_isEditing) ...[
            IconButton(
              icon: const Icon(Icons.picture_as_pdf),
              onPressed: _downloadPdf,
              tooltip: "Download PDF",
            ),
            IconButton(
              icon: const Icon(Icons.edit),
              onPressed: () => setState(() => _isEditing = true),
              tooltip: "Edit",
            ),
            IconButton(
              icon: const Icon(Icons.delete),
              onPressed: _deleteInvoice,
              tooltip: "Delete",
            ),
          ],
        ],
      ),
      body: _isEditing
          ? _buildEditForm(
              items,
              subtotal,
              gst,
              gstAmount,
              discount,
              grandTotal,
            )
          : _buildViewMode(
              items,
              subtotal,
              gst,
              gstAmount,
              discount,
              grandTotal,
            ),
    );
  }

  Widget _buildViewMode(
    List items,
    double subtotal,
    double gst,
    double gstAmount,
    double discount,
    double grandTotal,
  ) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Invoice Header
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.brand50,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _invoiceData!['invoiceNumber'] ?? 'N/A',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _formatDate(
                        (_invoiceData!['date'] as Timestamp).toDate(),
                      ),
                      style: TextStyle(color: Colors.grey.shade600),
                    ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: widget.invoiceType == "B2B"
                        ? AppColors.brand500
                        : AppColors.brand700,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    widget.invoiceType,
                    style: const TextStyle(color: Colors.white),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 20),

          // Customer Details
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    "Customer Details",
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  _detailRow("Name", _invoiceData!['customerName'] ?? 'N/A'),
                  _detailRow("Phone", _invoiceData!['customerPhone'] ?? 'N/A'),
                  if (_invoiceData!['employeeName'] != null &&
                      _invoiceData!['employeeName'] != '')
                    _detailRow("Employee", _invoiceData!['employeeName']),
                  if (_invoiceData!['customerAddress'] != null &&
                      _invoiceData!['customerAddress'] != '')
                    _detailRow("Address", _invoiceData!['customerAddress']),

                  if (widget.invoiceType == "B2B") ...[
                    if (_invoiceData!['gstNumber'] != null &&
                        _invoiceData!['gstNumber'] != '')
                      _detailRow("GST Number", _invoiceData!['gstNumber']),
                    if (_invoiceData!['panNumber'] != null &&
                        _invoiceData!['panNumber'] != '')
                      _detailRow("PAN Number", _invoiceData!['panNumber']),
                    if (_invoiceData!['orderNumber'] != null &&
                        _invoiceData!['orderNumber'] != '')
                      _detailRow("Order Number", _invoiceData!['orderNumber']),
                    if (_invoiceData!['dcNumber'] != null &&
                        _invoiceData!['dcNumber'] != '')
                      _detailRow("DC Number", _invoiceData!['dcNumber']),
                    if (_invoiceData!['lrNumber'] != null &&
                        _invoiceData!['lrNumber'] != '')
                      _detailRow("LR Number", _invoiceData!['lrNumber']),
                    if (_invoiceData!['vehicleNumber'] != null &&
                        _invoiceData!['vehicleNumber'] != '')
                      _detailRow(
                        "Vehicle Number",
                        _invoiceData!['vehicleNumber'],
                      ),
                    if (_invoiceData!['totalBoxes'] != null &&
                        _invoiceData!['totalBoxes'] != '')
                      _detailRow("Total Boxes", _invoiceData!['totalBoxes']),
                    if (_invoiceData!['transport'] != null &&
                        _invoiceData!['transport'] != '')
                      _detailRow("Transport", _invoiceData!['transport']),
                  ],

                  if (_invoiceData!['notes'] != null &&
                      _invoiceData!['notes'] != '')
                    _detailRow("Notes", _invoiceData!['notes']),
                ],
              ),
            ),
          ),

          const SizedBox(height: 20),

          // Items
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    "Items",
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: items.length,
                    separatorBuilder: (_, __) => const Divider(),
                    itemBuilder: (context, index) {
                      final item = items[index];
                      return Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: Text(item['productName'] ?? 'Unknown'),
                          ),
                          Expanded(
                            child: Text(
                              "x${item['quantity']}",
                              textAlign: TextAlign
                                  .center, // This is correct - inside the Text widget
                            ),
                          ),
                          Expanded(
                            child: Text(
                              "₹${(item['price'] * item['quantity']).toStringAsFixed(0)}",
                              textAlign: TextAlign.right,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 20),

          // Totals
          Card(
            color: Colors.grey.shade50,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  // _summaryRow("Total", subtotal + discount),
                  _summaryRow("Total", subtotal + discount),
                  if (discount > 0) _summaryRow("Discount", discount),
                  _summaryRow("Subtotal", subtotal),
                  if (gst > 0) _summaryRow("GST 18%)", gstAmount),
                  const Divider(),
                  _summaryRow(
                    "Grand Total",
                    subtotal + gstAmount,
                    isBold: true,
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 20),

          // WhatsApp Status
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.brand50,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                const Icon(Icons.message, color: AppColors.brand500),
                const SizedBox(width: 8),
                const Text("WhatsApp Status: "),
                Text(
                  _invoiceData!['whatsappStatus'] ?? 'pending',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEditForm(
    List items,
    double subtotal,
    double gst,
    double gstAmount,
    double discount,
    double grandTotal,
  ) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Customer Details Form
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    "Edit Customer Details",
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _customerNameController,
                    decoration: const InputDecoration(
                      labelText: "Customer Name",
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _customerPhoneController,
                    decoration: const InputDecoration(
                      labelText: "Phone Number",
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _customerAddressController,
                    decoration: const InputDecoration(
                      labelText: "Address",
                      border: OutlineInputBorder(),
                    ),
                    maxLines: 2,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _discountController,
                    decoration: const InputDecoration(
                      labelText: "Discount Amount",
                      border: OutlineInputBorder(),
                    ),
                    keyboardType: TextInputType.number,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _notesController,
                    decoration: const InputDecoration(
                      labelText: "Notes",
                      border: OutlineInputBorder(),
                    ),
                    maxLines: 2,
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 20),

          if (widget.invoiceType == "B2B") ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      "Edit B2B Details",
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _gstNumberController,
                      decoration: const InputDecoration(
                        labelText: "GST Number",
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _panNumberController,
                      decoration: const InputDecoration(
                        labelText: "PAN Number",
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _orderNumberController,
                      decoration: const InputDecoration(
                        labelText: "Order Number",
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _orderNumberController,
                      decoration: const InputDecoration(
                        labelText: "Order Number",
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _dcNumberController,
                      decoration: const InputDecoration(
                        labelText: "DC Number",
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _lrNumberController,
                      decoration: const InputDecoration(
                        labelText: "LR Number",
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _vehicleNumberController,
                      decoration: const InputDecoration(
                        labelText: "Vehicle Number",
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _totalBoxesController,
                      decoration: const InputDecoration(
                        labelText: "Total Boxes",
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _transportController,
                      decoration: const InputDecoration(
                        labelText: "Transport",
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],

          const SizedBox(height: 20),

          // Items (read-only in edit mode for simplicity)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    "Items",
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: items.length,
                    separatorBuilder: (_, __) => const Divider(),
                    itemBuilder: (context, index) {
                      final item = items[index];
                      return Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: Text(item['productName'] ?? 'Unknown'),
                          ),
                          Expanded(
                            child: Text(
                              "x${item['quantity']}",
                              textAlign: TextAlign.center,
                            ),
                          ),
                          Expanded(
                            child: Text(
                              "₹${(item['price'] * item['quantity']).toStringAsFixed(0)}",
                              textAlign: TextAlign.right,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 20),

          // Totals Preview
          Card(
            color: Colors.grey.shade50,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  _summaryRow("Total", subtotal),
                  // _summaryRow("Total", subtotal + discount),
                  _summaryRow(
                    "Discount",
                    double.tryParse(_discountController.text) ?? 0,
                  ),
                  _summaryRow("Subtotal", subtotal - discount),
                  if (gst > 0) _summaryRow("GST 18%)", gstAmount),
                  const Divider(),

                  _summaryRow(
                    "Grand Total",
                    subtotal +
                        gstAmount -
                        (double.tryParse(_discountController.text) ?? 0),
                    isBold: true,
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 20),

          Row(
            children: [
              Expanded(
                child: ElevatedButton(
                  onPressed: () => setState(() => _isEditing = false),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.error,
                  ),
                  child: const Text(
                    "Cancel",
                    style: TextStyle(color: Colors.white),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton(
                  onPressed: _saveChanges,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.brand500,
                  ),
                  child: const Text(
                    "Save Changes",
                    style: TextStyle(color: Colors.white),
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 20),
        ],
      ),
    );
  }

  Widget _detailRow(String label, String value) {
    final isPhone = label.toLowerCase().contains("phone");

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 100,
            child: Text(label, style: TextStyle(color: Colors.grey.shade600)),
          ),
          Expanded(child: Text(value)),
          if (isPhone)
            GestureDetector(
              onTap: () {
                Clipboard.setData(ClipboardData(text: value));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text("Phone number copied"),
                    duration: Duration(seconds: 1),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              },
              child: const Icon(Icons.copy, size: 16, color: Colors.grey),
            ),
        ],
      ),
    );
  }

  Widget _summaryRow(String title, double value, {bool isBold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            title,
            style: TextStyle(
              fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
              fontSize: isBold ? 16 : 14,
            ),
          ),
          Text(
            "₹${value.toStringAsFixed(2)}",
            style: TextStyle(
              fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
              fontSize: isBold ? 16 : 14,
              color: isBold ? AppColors.brand500 : null,
            ),
          ),
        ],
      ),
    );
  }
}
