import 'package:flutter/material.dart';
import 'package:tgsoft/themeData/colors.dart';
import 'package:provider/provider.dart';

import '../../models/purchase_invoice.dart';
import '../../models/product.dart';
import '../../providers/inventory_provider.dart';
import '../widgets/product_image.dart';
import '../models/payment_mode.dart';
import '../models/payment_record.dart';
import 'add_purchase_screen.dart';

class ViewInvoice extends StatelessWidget {
  final PurchaseInvoice existingInvoice;

  const ViewInvoice({super.key, required this.existingInvoice});

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<InventoryProvider>(context);

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        centerTitle: true,
        flexibleSpace: AppbarWidget(),
        title: const Text("Purchase Invoice"),
        actions: [
          IconButton(
            icon: const Icon(Icons.edit),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) =>
                      AddPurchaseScreen(existingInvoice: existingInvoice),
                ),
              );
            },
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: ListView(
          children: [
            // ----------------------------
            // INVOICE HEADER
            // ----------------------------
            Card(
              elevation: 3,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      existingInvoice.invoiceNumber,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text("Dealer: ${existingInvoice.dealerName}"),
                    Text(
                      "Date: ${existingInvoice.invoiceDate.toLocal().toString().split(' ')[0]}",
                    ),
                    // Text("Payment: ${existingInvoice.paymentTerms.type}"),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 20),

            // ----------------------------
            // ITEMS SECTION
            // ----------------------------
            Text("Items", style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 10),

            ...existingInvoice.items.map((item) {
              final product = provider.products.firstWhere(
                (p) => p.id == item.productId,
                orElse: () => Product.empty(),
              );

              return Card(
                margin: const EdgeInsets.symmetric(vertical: 6),
                child: ListTile(
                  leading: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: ProductImage(
                      imagePath: product.imagePath,
                      width: 50,
                      height: 50,
                    ),
                  ),

                  title: Text(product.name),

                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text("Qty: ${item.quantity}"),
                      Text("Rate: ₹${item.unitPrice.toStringAsFixed(2)}"),
                      Text(
                        "Total: ₹${(item.unitPrice * item.quantity).toStringAsFixed(2)}",
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                ),
              );
            }),

            const SizedBox(height: 20),

            // ----------------------------
            // TOTAL SECTION
            // ----------------------------
            Card(
              elevation: 3,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    _totalRow("Subtotal", existingInvoice.subtotal),
                    _totalRow("GST", existingInvoice.gstAmount),
                    const Divider(),
                    _totalRow(
                      "Grand Total",
                      existingInvoice.grandTotal,
                      isBold: true,
                    ),
                  ],
                ),
              ),
            ),

            // ----------------------------
            // PAYMENT SUMMARY
            // ----------------------------
            const SizedBox(height: 20),

            Card(
              elevation: 3,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      "Payment Summary",
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),

                    const SizedBox(height: 10),

                    _totalRow("Total Amount", existingInvoice.total),
                    _totalRow("Paid Amount", existingInvoice.paidAmount),

                    const Divider(),

                    _totalRow(
                      "Pending Amount",
                      existingInvoice.pendingAmount,
                      isBold: true,
                    ),

                    const SizedBox(height: 10),

                    Container(
                      padding: const EdgeInsets.symmetric(
                        vertical: 6,
                        horizontal: 12,
                      ),
                      decoration: BoxDecoration(
                        color: existingInvoice.isFullyPaid
                            ? AppColors.brand100
                            : AppColors.brand100,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        existingInvoice.isFullyPaid ? "PAID" : "DUE",
                        style: TextStyle(
                          color: existingInvoice.isFullyPaid
                              ? AppColors.success
                              : AppColors.warning,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // ----------------------------
            // PAYMENT HISTORY
            // ----------------------------
            const SizedBox(height: 20),

            Text(
              "Payment History",
              style: Theme.of(context).textTheme.titleMedium,
            ),

            const SizedBox(height: 10),

            if (existingInvoice.payments.isEmpty)
              const Text("No payments recorded.")
            else
              ...existingInvoice.payments.map((payment) {
                return Card(
                  child: ListTile(
                    leading: const Icon(Icons.payment),
                    title: Text("₹${payment.amount.toStringAsFixed(2)}"),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          "Date: ${payment.date.toLocal().toString().split(' ')[0]}",
                        ),
                        Text("Mode: ${payment.mode.name}"),
                        if (payment.referenceNumber != null &&
                            payment.referenceNumber!.isNotEmpty)
                          Text("Ref: ${payment.referenceNumber}"),
                      ],
                    ),
                    trailing: PopupMenuButton<String>(
                      onSelected: (value) {
                        if (value == "edit") {
                          _showEditPaymentDialog(context, payment);
                        } else if (value == "delete") {
                          _deletePayment(context, payment);
                        }
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: "edit", child: Text("Edit")),
                        PopupMenuItem(value: "delete", child: Text("Delete")),
                      ],
                    ),
                  ),
                );
              }),

            const SizedBox(height: 20),

            if (!existingInvoice.isFullyPaid)
              ElevatedButton.icon(
                onPressed: () => _showAddPaymentDialog(context),
                icon: const Icon(Icons.add, color: Colors.white),
                label: const Text(
                  "Add Payment",
                  style: TextStyle(color: Colors.white),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.brand500,
                  minimumSize: const Size(double.infinity, 45),
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _showAddPaymentDialog(BuildContext context) {
    final amountController = TextEditingController();
    PaymentMode selectedMode = PaymentMode.cash;
    final referenceController = TextEditingController();

    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: Colors.white,
        title: const Text("Add Payment", textAlign: TextAlign.center),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: amountController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: "Amount"),
            ),

            const SizedBox(height: 10),

            DropdownButtonFormField<PaymentMode>(
              initialValue: selectedMode,
              decoration: const InputDecoration(labelText: "Payment Mode"),
              items: PaymentMode.values
                  .map(
                    (mode) =>
                        DropdownMenuItem(value: mode, child: Text(mode.name)),
                  )
                  .toList(),
              onChanged: (value) {
                selectedMode = value!;
              },
            ),

            const SizedBox(height: 10),

            TextField(
              controller: referenceController,
              decoration: const InputDecoration(
                labelText: "Reference (Optional)",
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            style: TextButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () => Navigator.pop(context),
            child: const Text("Cancel", style: TextStyle(color: Colors.white)),
          ),
          TextButton(
            style: TextButton.styleFrom(backgroundColor: AppColors.brand500),
            onPressed: () async {
              final amount = double.tryParse(amountController.text) ?? 0;

              if (amount <= 0) return;

              final newPayment = PaymentRecord(
                id: DateTime.now().millisecondsSinceEpoch.toString(),
                date: DateTime.now(),
                amount: amount,
                mode: selectedMode,
                referenceNumber: referenceController.text,
              );

              final provider = Provider.of<InventoryProvider>(
                context,
                listen: false,
              );

              existingInvoice.payments = List.from(existingInvoice.payments)
                ..add(newPayment);

              await provider.updatePurchasePayments(existingInvoice);

              if (!context.mounted) {
                return;
              }

              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text("Payment added successfully")),
              );

              Navigator.pop(context);
            },
            child: const Text("Save", style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  void _showEditPaymentDialog(BuildContext context, PaymentRecord payment) {
    final amountController = TextEditingController(
      text: payment.amount.toString(),
    );
    final referenceController = TextEditingController(
      text: payment.referenceNumber ?? "",
    );

    PaymentMode selectedMode = payment.mode;

    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text("Edit Payment"),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: amountController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: "Amount"),
            ),

            const SizedBox(height: 10),

            DropdownButtonFormField<PaymentMode>(
              initialValue: selectedMode,
              decoration: const InputDecoration(labelText: "Payment Mode"),
              items: PaymentMode.values
                  .map(
                    (mode) =>
                        DropdownMenuItem(value: mode, child: Text(mode.name)),
                  )
                  .toList(),
              onChanged: (value) {
                selectedMode = value!;
              },
            ),

            const SizedBox(height: 10),

            TextField(
              controller: referenceController,
              decoration: const InputDecoration(
                labelText: "Reference (Optional)",
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text("Cancel"),
          ),
          TextButton(
            onPressed: () async {
              final newAmount = double.tryParse(amountController.text) ?? 0;

              if (newAmount <= 0) return;

              // 🔥 Prevent Overpayment
              final otherPaymentsTotal = existingInvoice.payments
                  .where((p) => p.id != payment.id)
                  .fold(0.0, (sum, p) => sum + p.amount);

              if (otherPaymentsTotal + newAmount > existingInvoice.total) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text("Amount exceeds invoice total")),
                );
                return;
              }

              payment.amount = newAmount;
              payment.mode = selectedMode;
              payment.referenceNumber = referenceController.text;

              Provider.of<InventoryProvider>(
                context,
                listen: false,
              ).updatePurchasePayments(existingInvoice);

              Navigator.pop(context);
            },
            child: const Text("Update"),
          ),
        ],
      ),
    );
  }

  void _deletePayment(BuildContext context, PaymentRecord payment) {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text("Delete Payment"),
        content: const Text("Are you sure you want to delete this payment?"),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text("Cancel"),
          ),
          TextButton(
            onPressed: () async {
              existingInvoice.payments = existingInvoice.payments
                  .where((p) => p.id != payment.id)
                  .toList();

              Provider.of<InventoryProvider>(
                context,
                listen: false,
              ).updatePurchasePayments(existingInvoice);

              Navigator.pop(context); // close dialog
            },
            child: const Text(
              "Delete",
              style: TextStyle(color: AppColors.error),
            ),
          ),
        ],
      ),
    );
  }

  Widget _totalRow(String label, double amount, {bool isBold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
            ),
          ),
          Text(
            "₹${amount.toStringAsFixed(2)}",
            style: TextStyle(
              fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
            ),
          ),
        ],
      ),
    );
  }
}
