import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:tgsoft/models/payment_mode.dart';
import 'package:tgsoft/models/product.dart';
import 'package:tgsoft/models/bill_checkout_draft.dart';
import 'package:tgsoft/models/dealer.dart';
import 'package:tgsoft/models/sales_invoice.dart';
import 'package:tgsoft/providers/business_owner_provider.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../providers/inventory_provider.dart';
import '../models/bill_type.dart';

import '../models/invoice.dart';
import '../models/invoice_item.dart';
import '../models/employee.dart';
import '../providers/bank_provider.dart';
import '../providers/employee_provider.dart';
import '../services/generateB2BBill.dart';
import '../services/generateB2CBill.dart';
import '../services/firestore_invoice_transactions.dart';
import '../services/invoice_callable_payload.dart';
import '../services/whatsapp_bill_sharing.dart';
import '../widgets/product_image.dart';

import 'package:tgsoft/themeData/colors.dart';
import 'package:tgsoft/widgets/global_loading_animation.dart';

class CartPage extends StatefulWidget {
  final BillType invoicetype;
  final String cartTitle;
  final VoidCallback? onNavigateHome;

  const CartPage({
    super.key,
    required this.invoicetype,
    required this.cartTitle,
    this.onNavigateHome,
  });

  @override
  CartPageState createState() => CartPageState();
}

class CartPageState extends State<CartPage> {
  final BillCheckoutDraftCollection _billDrafts = BillCheckoutDraftCollection();
  bool _isGeneratingBill = false;
  bool _showCheckout = true;
  String? _pendingInvoiceId;
  String? _pendingInvoiceNumber;

  late BillType billType = widget.invoicetype;

  final TextEditingController customerName = TextEditingController();
  final TextEditingController phone = TextEditingController();
  final TextEditingController address = TextEditingController();
  final TextEditingController salesPerson = TextEditingController();
  final TextEditingController notes = TextEditingController();
  final TextEditingController discountController = TextEditingController(
    text: "0",
  );
  final TextEditingController gstInController = TextEditingController();
  final TextEditingController panNoController = TextEditingController();
  final TextEditingController orderNumberController = TextEditingController();
  final TextEditingController dcNumberController = TextEditingController();
  final TextEditingController lrNumberController = TextEditingController();
  final TextEditingController vehicleNumberController = TextEditingController();
  final TextEditingController totalBoxesController = TextEditingController();
  final TextEditingController transportController = TextEditingController();

  final TextEditingController orderDateController = TextEditingController();
  final TextEditingController dcDateController = TextEditingController();
  final TextEditingController lrDateController = TextEditingController();
  final TextEditingController dueDateController = TextEditingController();

  DateTime? deliveryDate;
  DateTime? orderDate;
  DateTime? dcDate;
  DateTime? dueDate;
  DateTime? lrDate;

  String? selectedBankId;
  String? selectedDealerId;

  bool gstEnabled = true;
  String paymentMethod = "Cash";
  String type = "Sales";

  String? _selectedEmployeeId;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    deliveryDate = DateTime(now.year, now.month, now.day);
  }

  @override
  void dispose() {
    for (final controller in [
      customerName,
      phone,
      address,
      salesPerson,
      notes,
      discountController,
      gstInController,
      panNoController,
      orderNumberController,
      dcNumberController,
      lrNumberController,
      vehicleNumberController,
      totalBoxesController,
      transportController,
      orderDateController,
      dcDateController,
      lrDateController,
      dueDateController,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  void prepareToLeaveCart() {
    if (_billDrafts.isNotEmpty) {
      _saveActiveBill(Provider.of<InventoryProvider>(context, listen: false));
      if (_showCheckout) {
        setState(() => _showCheckout = false);
      }
    }
  }

  bool prepareToOpenCart() {
    if (_billDrafts.isEmpty) {
      _showCheckout = true;
      return true;
    }
    _saveActiveBill(Provider.of<InventoryProvider>(context, listen: false));
    return _showCheckout || _billDrafts.pendingBills.isNotEmpty;
  }

  void handleBackNavigation() {
    if (_showCheckout && _billDrafts.pendingBills.isNotEmpty) {
      _returnToPendingBills();
    } else {
      _navigateHome();
    }
  }

  Future<void> pickDate({
    required TextEditingController controller,
    required Function(DateTime) onSelected,
  }) async {
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
    );

    if (pickedDate != null) {
      setState(() {
        controller.text =
            "${pickedDate.day}/${pickedDate.month}/${pickedDate.year}";
        onSelected(pickedDate);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<InventoryProvider>(context);

    double actualtotal = provider.cart.fold(
      0,
      (sum, item) => sum + (item.quantity * item.unitPrice),
    );

    double discount = double.tryParse(discountController.text) ?? 0;

    double subtotal = actualtotal - discount;

    // double gst = (billType == BillType.b2b && gstEnabled) ? subtotal * 0.18 : 0;
    double gst = (gstEnabled) ? subtotal * 0.18 : 0;

    double total = subtotal + gst;

    double maxAllowedDiscount = provider.cart.fold(0.0, (sum, item) {
      final product = provider.products.firstWhere(
        (p) => p.id == item.productId,
        orElse: () => Product.empty(),
      );
      return sum + (item.quantity * (product.maxDiscount ?? 0.0));
    });

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: _isGeneratingBill ? null : handleBackNavigation,
        ),
        title: Text(
          _billDrafts.isNotEmpty && !_showCheckout ? 'Cart' : widget.cartTitle,
        ),
        flexibleSpace: AppbarWidget(),
        actions: [
          IconButton(
            icon: const Icon(Icons.delete_forever),
            onPressed: _isGeneratingBill
                ? null
                : () => _clearBillsAndExit(provider),
          ),
        ],
      ),

      body: _billDrafts.isNotEmpty && !_showCheckout
          ? AbsorbPointer(
              absorbing: _isGeneratingBill,
              child: _buildPendingBillsCart(provider),
            )
          : provider.cart.isEmpty && _billDrafts.isEmpty
          ? const Center(child: Text("Cart is empty"))
          : AbsorbPointer(
              absorbing: _isGeneratingBill,
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(12),
                child: Form(
                  key: ValueKey('bill-${_billDrafts.activeIndex}'),
                  child: Column(
                    children: [
                      _buildBillManagement(provider),

                      if (provider.cart.isEmpty && _billDrafts.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Column(
                            children: [
                              const Text(
                                'This bill has no products yet. Add products from Home.',
                              ),
                              TextButton.icon(
                                onPressed: _isGeneratingBill
                                    ? null
                                    : _navigateHome,
                                icon: const Icon(Icons.add_shopping_cart),
                                label: const Text('Add Products'),
                              ),
                            ],
                          ),
                        ),

                      /// ================= CART ITEMS =================
                      const Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          "Items",
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),

                      const SizedBox(height: 10),

                      ...provider.cart.map((item) {
                        final product = provider.products.firstWhere(
                          (p) => p.id == item.productId,
                        );

                        final total = item.quantity * item.unitPrice;

                        return Container(
                          margin: const EdgeInsets.symmetric(vertical: 10),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: Colors.black),
                            color: Colors.white,
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withOpacity(0.08),
                                blurRadius: 10,
                                offset: const Offset(0, 5),
                              ),
                            ],
                          ),
                          child: Row(
                            children: [
                              /// PRODUCT IMAGE
                              Stack(
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(12),
                                    child: ProductImage(
                                      imagePath: product.imagePath,
                                      width: 85,
                                      height: 85,
                                    ),
                                  ),

                                  /// PRICE TAG
                                  // Positioned(
                                  //   bottom: 0,
                                  //   right: 0,
                                  //   child: Container(
                                  //     padding:
                                  //     const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  //     decoration: BoxDecoration(
                                  //       color: AppColors.brand500,
                                  //       borderRadius: BorderRadius.circular(8),
                                  //     ),
                                  //     child: Text(
                                  //       "₹${item.unitPrice}",
                                  //       style: const TextStyle(
                                  //         color: Colors.white,
                                  //         fontSize: 12,
                                  //         fontWeight: FontWeight.bold,
                                  //       ),
                                  //     ),
                                  //   ),
                                  // ),
                                ],
                              ),

                              const SizedBox(width: 28),

                              /// DETAILS
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      product.name,
                                      style: const TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),

                                    const SizedBox(height: 6),

                                    Text(
                                      "Total: ₹$total",
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.brand600,
                                      ),
                                    ),

                                    const SizedBox(height: 8),

                                    /// QUANTITY STEPPER
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.grey.shade100,
                                        borderRadius: BorderRadius.circular(20),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          IconButton(
                                            icon: const Icon(
                                              Icons.remove,
                                              size: 18,
                                            ),
                                            onPressed: () {
                                              provider.decreaseCartItem(
                                                item.productId,
                                              );
                                            },
                                          ),

                                          Text(
                                            item.quantity.toString(),
                                            style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 15,
                                            ),
                                          ),

                                          IconButton(
                                            icon: const Icon(
                                              Icons.add,
                                              size: 18,
                                            ),
                                            onPressed: () {
                                              provider.addToCart(product);
                                            },
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),

                              /// DELETE BUTTON
                              IconButton(
                                icon: const Icon(
                                  Icons.delete_outline,
                                  color: AppColors.error,
                                ),
                                onPressed: () {
                                  provider.removeFromCart(item.productId);
                                },
                              ),
                            ],
                          ),
                        );
                      }),

                      const Divider(height: 30),

                      /// ================= DISCOUNT & GST =================
                      // TextFormField(
                      //   controller: discountController,
                      //   keyboardType: TextInputType.number,
                      //   decoration: InputDecoration(
                      //     labelText: "Discount Amount",
                      //     enabledBorder: OutlineInputBorder(
                      //       borderSide: const BorderSide(
                      //         color: Colors.grey,
                      //         width: 1.0,
                      //       ),
                      //       borderRadius: BorderRadius.circular(8.0),
                      //     ),
                      //     focusedBorder: OutlineInputBorder(
                      //       borderSide: const BorderSide(
                      //         color: AppColors.brand700,
                      //         width: 2.0,
                      //       ),
                      //       borderRadius: BorderRadius.circular(8.0),
                      //     ),
                      //   ),
                      //   onChanged: (_) => setState(() {}),
                      // ),
                      TextFormField(
                        controller: discountController,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: "Discount Amount",
                          // helperText: "Max allowed discount: ₹${maxAllowedDiscount.toStringAsFixed(2)}",
                          enabledBorder: OutlineInputBorder(
                            borderSide: const BorderSide(
                              color: Colors.grey,
                              width: 1.0,
                            ),
                            borderRadius: BorderRadius.circular(8.0),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderSide: const BorderSide(
                              color: AppColors.brand500,
                              width: 2.0,
                            ),
                            borderRadius: BorderRadius.circular(8.0),
                          ),
                          errorBorder: OutlineInputBorder(
                            borderSide: const BorderSide(
                              color: AppColors.error,
                              width: 1.0,
                            ),
                            borderRadius: BorderRadius.circular(8.0),
                          ),
                          focusedErrorBorder: OutlineInputBorder(
                            borderSide: const BorderSide(
                              color: AppColors.error,
                              width: 2.0,
                            ),
                            borderRadius: BorderRadius.circular(8.0),
                          ),
                        ),
                        onChanged: (value) {
                          double enteredDiscount =
                              double.tryParse(value) ?? 0.0;

                          // If entered amount exceeds the max allowed limit, clamp it instantly
                          if (enteredDiscount > maxAllowedDiscount) {
                            discountController.text = maxAllowedDiscount
                                .toStringAsFixed(2);
                            // Keep cursor position at the end of the text field
                            discountController.selection =
                                TextSelection.fromPosition(
                                  TextPosition(
                                    offset: discountController.text.length,
                                  ),
                                );
                          }

                          setState(() {});
                        },
                      ),

                      const SizedBox(height: 10),

                      SwitchListTile(
                        activeThumbColor: Colors.white,
                        inactiveThumbColor: AppColors.brand500,
                        activeTrackColor: AppColors.brand500,
                        title: const Text("Enable GST (18%)"),
                        value: gstEnabled,
                        onChanged: (val) {
                          setState(() {
                            gstEnabled = val;
                          });
                        },
                      ),

                      const SizedBox(height: 10),

                      /// ================= PAYMENT =================
                      DropdownButtonFormField(
                        initialValue: paymentMethod,
                        decoration: InputDecoration(
                          labelText: "Payment Method",
                          enabledBorder: OutlineInputBorder(
                            borderSide: const BorderSide(
                              color: Colors.grey,
                              width: 1.0,
                            ),
                            borderRadius: BorderRadius.circular(8.0),
                          ),
                        ),
                        items: const [
                          DropdownMenuItem(value: "Cash", child: Text("Cash")),
                          DropdownMenuItem(value: "Card", child: Text("Card")),
                          DropdownMenuItem(value: "UPI", child: Text("UPI")),
                        ],
                        onChanged: (val) {
                          setState(() {
                            paymentMethod = val!;
                          });
                        },
                      ),

                      const Divider(height: 30),

                      /// ================= BILL TYPE =================
                      // const SizedBox(height: 20),
                      //
                      // const Align(
                      //   alignment: Alignment.centerLeft,
                      //   child: Text(
                      //     "Invoice Type",
                      //     style: TextStyle(
                      //       fontSize: 18,
                      //       fontWeight: FontWeight.bold,
                      //     ),
                      //   ),
                      // ),
                      //
                      // const SizedBox(height: 10),

                      // RadioGroup<BillType>(
                      //   groupValue: billType,
                      //   onChanged: (BillType? val) {
                      //     setState(() {
                      //       billType = val!;
                      //       gstEnabled = billType == BillType.b2b;
                      //     });
                      //   },
                      //   child: Column(
                      //     children: [
                      //       RadioListTile<BillType>(
                      //         activeColor: AppColors.brand600,
                      //         title: const Text("B2C"),
                      //         value: BillType.b2c,
                      //       ),
                      //       RadioListTile<BillType>(
                      //         activeColor: AppColors.brand600,
                      //         title: const Text("B2B"),
                      //         value: BillType.b2b,
                      //       ),
                      //     ],
                      //   ),
                      // ),

                      /// ================= CUSTOMER DETAILS =================
                      const Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          "Customer Details",
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),

                      const SizedBox(height: 10),

                      if (billType == BillType.b2c)
                        TextFormField(
                          controller: customerName,
                          decoration: InputDecoration(
                            labelText: "Customer Name",
                            enabledBorder: OutlineInputBorder(
                              borderSide: const BorderSide(
                                color: Colors.grey,
                                width: 1.0,
                              ),
                              borderRadius: BorderRadius.circular(8.0),
                            ),
                          ),
                        ),

                      if (billType == BillType.b2c) const SizedBox(height: 10),

                      if (billType == BillType.b2b)
                        Consumer<InventoryProvider>(
                          builder: (context, inventoryProvider, _) {
                            return DropdownButtonFormField<String>(
                              initialValue: selectedDealerId,
                              hint: const Text("Select Dealer"),
                              items: inventoryProvider.dealers.map((dealer) {
                                return DropdownMenuItem(
                                  value: dealer.id,
                                  child: Text(dealer.name),
                                );
                              }).toList(),
                              onChanged: (value) {
                                setState(() {
                                  selectedDealerId = value;
                                  final Dealer? dealer = inventoryProvider
                                      .dealers
                                      .cast<Dealer?>()
                                      .firstWhere(
                                        (dealer) => dealer?.id == value,
                                        orElse: () => null,
                                      );
                                  if (dealer != null &&
                                      dealer.phone.trim().isNotEmpty) {
                                    phone.text = dealer.phone;
                                  }
                                });
                              },
                            );
                          },
                        ),

                      if (billType == BillType.b2b) const SizedBox(height: 10),

                      TextFormField(
                        controller: phone,
                        keyboardType: TextInputType.phone,
                        decoration: InputDecoration(
                          labelText: "Phone Number",
                          enabledBorder: OutlineInputBorder(
                            borderSide: const BorderSide(
                              color: Colors.grey,
                              width: 1.0,
                            ),
                            borderRadius: BorderRadius.circular(8.0),
                          ),
                        ),
                      ),

                      const SizedBox(height: 10),

                      Consumer<EmployeeProvider>(
                        builder: (context, employeeProvider, _) {
                          final employees = employeeProvider.employees;
                          final selectedEmployeeExists = employees.any(
                            (employee) => employee.id == _selectedEmployeeId,
                          );
                          if (employeeProvider.isLoading && employees.isEmpty) {
                            return const InputDecorator(
                              decoration: InputDecoration(
                                labelText: 'Employee',
                              ),
                              child: Row(
                                children: [
                                  SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: GlobalLoadingAnimation(
                                      strokeWidth: 2,
                                    ),
                                  ),
                                  SizedBox(width: 10),
                                  Text('Loading employees...'),
                                ],
                              ),
                            );
                          }
                          if (employeeProvider.errorMessage != null &&
                              employees.isEmpty) {
                            return InputDecorator(
                              decoration: const InputDecoration(
                                labelText: 'Employee',
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(employeeProvider.errorMessage!),
                                  ),
                                  TextButton(
                                    onPressed: employeeProvider.retry,
                                    child: const Text('Retry'),
                                  ),
                                ],
                              ),
                            );
                          }
                          if (employees.isEmpty) {
                            return const InputDecorator(
                              decoration: InputDecoration(
                                labelText: 'Employee',
                              ),
                              child: Text('No employees available'),
                            );
                          }
                          return DropdownButtonFormField<String>(
                            initialValue: selectedEmployeeExists
                                ? _selectedEmployeeId
                                : null,
                            decoration: InputDecoration(
                              labelText: 'Employee',
                              enabledBorder: OutlineInputBorder(
                                borderSide: const BorderSide(
                                  color: Colors.grey,
                                  width: 1,
                                ),
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            hint: const Text('Select Employee'),
                            items: employees
                                .map(
                                  (employee) => DropdownMenuItem(
                                    value: employee.id,
                                    child: Text(employee.name),
                                  ),
                                )
                                .toList(),
                            onChanged: (value) {
                              setState(() => _selectedEmployeeId = value);
                            },
                          );
                        },
                      ),

                      const SizedBox(height: 10),

                      if (billType == BillType.b2b)
                        TextFormField(
                          controller: totalBoxesController,
                          decoration: InputDecoration(
                            labelText: "Total Boxes",
                            enabledBorder: OutlineInputBorder(
                              borderSide: const BorderSide(
                                color: Colors.grey,
                                width: 1.0,
                              ),
                              borderRadius: BorderRadius.circular(8.0),
                            ),
                          ),
                        ),

                      if (billType == BillType.b2b) const SizedBox(height: 10),

                      if (billType == BillType.b2b)
                        TextFormField(
                          controller: transportController,
                          decoration: InputDecoration(
                            labelText: "Transport",
                            enabledBorder: OutlineInputBorder(
                              borderSide: const BorderSide(
                                color: Colors.grey,
                                width: 1.0,
                              ),
                              borderRadius: BorderRadius.circular(8.0),
                            ),
                          ),
                        ),

                      if (billType == BillType.b2b) const SizedBox(height: 10),

                      if (billType == BillType.b2b)
                        TextFormField(
                          controller: vehicleNumberController,
                          decoration: InputDecoration(
                            labelText: "Vehicle Number",
                            enabledBorder: OutlineInputBorder(
                              borderSide: const BorderSide(
                                color: Colors.grey,
                                width: 1.0,
                              ),
                              borderRadius: BorderRadius.circular(8.0),
                            ),
                          ),
                        ),

                      if (billType == BillType.b2b) const SizedBox(height: 10),

                      if (billType == BillType.b2b)
                        TextFormField(
                          controller: orderNumberController,
                          decoration: InputDecoration(
                            labelText: "Order Number",
                            enabledBorder: OutlineInputBorder(
                              borderSide: const BorderSide(
                                color: Colors.grey,
                                width: 1.0,
                              ),
                              borderRadius: BorderRadius.circular(8.0),
                            ),
                          ),
                        ),

                      if (billType == BillType.b2b) const SizedBox(height: 10),

                      if (billType == BillType.b2b)
                        TextFormField(
                          controller: orderDateController,
                          readOnly: true,
                          decoration: InputDecoration(
                            labelText: "Order Date",
                            enabledBorder: OutlineInputBorder(
                              borderSide: const BorderSide(
                                color: Colors.grey,
                                width: 1.0,
                              ),
                              borderRadius: BorderRadius.circular(8.0),
                            ),
                            suffixIcon: Icon(Icons.calendar_today),
                          ),
                          onTap: () => pickDate(
                            controller: orderDateController,
                            onSelected: (date) => orderDate = date,
                          ),
                        ),

                      if (billType == BillType.b2b) const SizedBox(height: 10),

                      if (billType == BillType.b2b)
                        TextFormField(
                          controller: dcNumberController,
                          decoration: InputDecoration(
                            labelText: "DC Number",
                            enabledBorder: OutlineInputBorder(
                              borderSide: const BorderSide(
                                color: Colors.grey,
                                width: 1.0,
                              ),
                              borderRadius: BorderRadius.circular(8.0),
                            ),
                          ),
                        ),

                      if (billType == BillType.b2b) const SizedBox(height: 10),

                      if (billType == BillType.b2b)
                        TextFormField(
                          controller: dcDateController,
                          readOnly: true,
                          decoration: InputDecoration(
                            labelText: "DC Date",
                            enabledBorder: OutlineInputBorder(
                              borderSide: const BorderSide(
                                color: Colors.grey,
                                width: 1.0,
                              ),
                              borderRadius: BorderRadius.circular(8.0),
                            ),
                            suffixIcon: Icon(Icons.calendar_today),
                          ),
                          onTap: () => pickDate(
                            controller: dcDateController,
                            onSelected: (date) => dcDate = date,
                          ),
                        ),

                      if (billType == BillType.b2b) const SizedBox(height: 10),

                      if (billType == BillType.b2b)
                        TextFormField(
                          controller: lrNumberController,
                          decoration: InputDecoration(
                            labelText: "LR Number",
                            enabledBorder: OutlineInputBorder(
                              borderSide: const BorderSide(
                                color: Colors.grey,
                                width: 1.0,
                              ),
                              borderRadius: BorderRadius.circular(8.0),
                            ),
                          ),
                        ),

                      if (billType == BillType.b2b) const SizedBox(height: 10),

                      if (billType == BillType.b2b)
                        TextFormField(
                          controller: lrDateController,
                          readOnly: true,
                          decoration: InputDecoration(
                            labelText: "LR Date",
                            enabledBorder: OutlineInputBorder(
                              borderSide: const BorderSide(
                                color: Colors.grey,
                                width: 1.0,
                              ),
                              borderRadius: BorderRadius.circular(8.0),
                            ),
                            suffixIcon: Icon(Icons.calendar_today),
                          ),
                          onTap: () => pickDate(
                            controller: lrDateController,
                            onSelected: (date) => lrDate = date,
                          ),
                        ),

                      if (billType == BillType.b2b) const SizedBox(height: 10),

                      if (billType == BillType.b2b)
                        TextFormField(
                          controller: dueDateController,
                          readOnly: true,
                          decoration: InputDecoration(
                            labelText: "Due Date",
                            enabledBorder: OutlineInputBorder(
                              borderSide: const BorderSide(
                                color: Colors.grey,
                                width: 1.0,
                              ),
                              borderRadius: BorderRadius.circular(8.0),
                            ),
                            suffixIcon: Icon(Icons.calendar_today),
                          ),
                          onTap: () => pickDate(
                            controller: dueDateController,
                            onSelected: (date) => dueDate = date,
                          ),
                        ),

                      if (billType == BillType.b2b) const SizedBox(height: 10),

                      if (billType == BillType.b2c)
                        TextFormField(
                          controller: address,
                          decoration: InputDecoration(
                            labelText: "Address",
                            enabledBorder: OutlineInputBorder(
                              borderSide: const BorderSide(
                                color: Colors.grey,
                                width: 1.0,
                              ),
                              borderRadius: BorderRadius.circular(8.0),
                            ),
                          ),
                        ),

                      if (billType == BillType.b2c) const SizedBox(height: 10),

                      /// ================= TYPE =================
                      DropdownButtonFormField(
                        initialValue: type,
                        decoration: InputDecoration(
                          labelText: "Type",
                          enabledBorder: OutlineInputBorder(
                            borderSide: const BorderSide(
                              color: Colors.grey,
                              width: 1.0,
                            ),
                            borderRadius: BorderRadius.circular(8.0),
                          ),
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: "Sales",
                            child: Text("Sales"),
                          ),
                          DropdownMenuItem(
                            value: "Service",
                            child: Text("Service"),
                          ),
                        ],
                        onChanged: (val) {
                          setState(() {
                            type = val!;
                          });
                        },
                      ),
                      const SizedBox(height: 12),
                      InputDecorator(
                        decoration: InputDecoration(
                          labelText: 'Delivery Date',
                          prefixIcon: const Icon(Icons.calendar_today),
                          enabledBorder: OutlineInputBorder(
                            borderSide: const BorderSide(
                              color: Colors.grey,
                              width: 1.0,
                            ),
                            borderRadius: BorderRadius.circular(8.0),
                          ),
                        ),
                        child: Text(
                          DateFormat('dd/MM/yyyy').format(deliveryDate!),
                        ),
                      ),

                      /// ================= SELECT BANK =================
                      if (billType == BillType.b2b)
                        Consumer<BankProvider>(
                          builder: (context, bankProvider, _) {
                            return DropdownButtonFormField<String>(
                              decoration: InputDecoration(
                                labelText: "Select Bank",
                                enabledBorder: OutlineInputBorder(
                                  borderSide: const BorderSide(
                                    color: Colors.grey,
                                    width: 1,
                                  ),
                                  borderRadius: BorderRadius.circular(8.0),
                                ),
                              ),
                              initialValue: selectedBankId,
                              hint: const Text("Select Bank"),
                              items: bankProvider.banks.map((bank) {
                                return DropdownMenuItem(
                                  value: bank.id,
                                  child: Text(bank.bankName),
                                );
                              }).toList(),
                              onChanged: (value) {
                                setState(() {
                                  selectedBankId = value;
                                });
                              },
                            );
                          },
                        ),

                      const SizedBox(height: 30),

                      /// ================= TOTAL SUMMARY =================
                      Card(
                        elevation: 50, // Removes the shadow
                        shape: RoundedRectangleBorder(
                          side: BorderSide(
                            color: AppColors.brand500, // Subtle border color
                            width: 2,
                          ),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            children: [
                              _summaryRow("Total", actualtotal),
                              const DottedDivider(),
                              _summaryRow("Discount", discount),
                              const DottedDivider(),
                              _summaryRow("Subtotal", subtotal),
                              const DottedDivider(),
                              _summaryRow("GST", gst),
                              const Divider(),
                              _summaryRow("Total", total, isBold: true),
                            ],
                          ),
                        ),
                      ),

                      const SizedBox(height: 20),

                      /// ================= ACTION BUTTONS =================
                      Row(
                        children: [
                          // Expanded(
                          //   child: ElevatedButton(
                          //     onPressed: () {
                          //       provider.clearCart();
                          //       Navigator.pop(context);
                          //     },
                          //     style: ElevatedButton.styleFrom(
                          //       backgroundColor: AppColors.brand700,
                          //     ),
                          //     child: const Text(
                          //       "Clear Cart",
                          //       style: TextStyle(color: Colors.white),
                          //     ),
                          //   ),
                          // ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.brand500,
                              ),
                              onPressed: _isGeneratingBill
                                  ? null
                                  : () {
                                      if (_billDrafts.isEmpty) {
                                        _generateBill(
                                          context,
                                          total,
                                          actualtotal,
                                          discount,
                                          subtotal,
                                          gst,
                                        );
                                      } else {
                                        _generateCurrentDraft(
                                          provider,
                                          total,
                                          actualtotal,
                                          discount,
                                          subtotal,
                                          gst,
                                        );
                                      }
                                    },
                              child: const Text(
                                "Generate Bill",
                                style: TextStyle(color: Colors.white),
                              ),
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: 15),
                    ],
                  ),
                ),
              ),
            ),
    );
  }

  Widget _summaryRow(String title, double value, {bool isBold = false}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          title,
          style: TextStyle(
            fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
          ),
        ),
        Text(
          "₹${value.toStringAsFixed(2)}",
          style: TextStyle(
            fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
          ),
        ),
      ],
    );
  }

  Widget _buildBillManagement(InventoryProvider provider) {
    if (_billDrafts.isEmpty) {
      return Align(
        alignment: Alignment.centerRight,
        child: OutlinedButton.icon(
          onPressed: _isGeneratingBill ? null : () => _addAnotherBill(provider),
          icon: const Icon(Icons.add),
          label: const Text('Add Another Bill'),
        ),
      );
    }

    final activeDraft = _billDrafts[_billDrafts.activeIndex];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Expanded(
              child: Text(
                'Editing ${_billDraftLabel(activeDraft, _billDrafts.activeIndex, provider)}',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            if (_billDrafts.length > 1 && !activeDraft.isSaved)
              TextButton.icon(
                onPressed: _isGeneratingBill
                    ? null
                    : () => _removeBill(_billDrafts.activeIndex, provider),
                icon: const Icon(Icons.delete_outline),
                label: const Text('Remove'),
              ),
            if (activeDraft.error != null)
              Flexible(
                child: Text(
                  activeDraft.error!,
                  style: const TextStyle(color: Colors.red),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildPendingBillsCart(InventoryProvider provider) {
    _saveActiveBill(provider);
    final pendingBills = _billDrafts.pendingBills.toList();
    if (pendingBills.isEmpty) return const SizedBox.shrink();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'Pending Customer Bills (${pendingBills.length})',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 12),
        for (final draft in pendingBills)
          Builder(
            builder: (context) {
              final index = _billDrafts.indexOf(draft);
              final actualTotal = draft.cartItems.fold<double>(
                0,
                (total, item) => total + item.quantity * item.unitPrice,
              );
              final discount = double.tryParse(draft.discount) ?? 0;
              final subtotal = actualTotal - discount;
              final gst = draft.gstEnabled ? subtotal * 0.18 : 0;
              final total = subtotal + gst;

              return Card(
                child: ListTile(
                  title: Text(_billDraftLabel(draft, index, provider)),
                  subtitle: Text(
                    '${draft.cartItems.length} product(s) · '
                    'Total ₹${total.toStringAsFixed(2)}'
                    '${draft.error == null ? '' : '\n${draft.error}'}',
                  ),
                  isThreeLine: draft.error != null,
                  onTap: () => _openBill(index, provider),
                  trailing: IconButton(
                    tooltip: 'Remove bill',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => _removeBill(index, provider),
                  ),
                ),
              );
            },
          ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: _isGeneratingBill ? null : () => _addAnotherBill(provider),
          icon: const Icon(Icons.add),
          label: const Text('Add Another Bill'),
        ),
      ],
    );
  }

  String _billDraftLabel(
    BillCheckoutDraft draft,
    int index,
    InventoryProvider provider,
  ) {
    final status = draft.isSaved
        ? 'Saved'
        : draft.error != null
        ? 'Needs attention'
        : 'Draft';
    var name = index == _billDrafts.activeIndex
        ? customerName.text.trim()
        : draft.customerName.trim();
    final dealerId = index == _billDrafts.activeIndex
        ? selectedDealerId
        : draft.selectedDealerId;
    if (draft.billType == BillType.b2b && dealerId != null) {
      for (final dealer in provider.dealers) {
        if (dealer.id == dealerId) {
          name = dealer.name;
          break;
        }
      }
    }
    return name.isEmpty ? 'Bill ${index + 1} · $status' : '$name · $status';
  }

  void _addAnotherBill(InventoryProvider provider) {
    if (_isGeneratingBill) return;
    if (_billDrafts.isEmpty) {
      final firstBill = BillCheckoutDraft(billType: billType);
      _billDrafts.add(firstBill);
      _captureCurrentBill(firstBill, provider);
    } else {
      _saveActiveBill(provider, detachCart: true);
    }

    final newBill = BillCheckoutDraft(
      billType: billType,
      gstEnabled: gstEnabled,
      paymentMethod: paymentMethod,
      type: type,
      selectedEmployeeId: _selectedEmployeeId,
      deliveryDate: deliveryDate,
    );
    _billDrafts.add(newBill);
    _billDrafts.select(_billDrafts.length - 1);
    _restoreBill(newBill, provider);
    setState(() => _showCheckout = false);
    widget.onNavigateHome?.call();
  }

  void _openBill(int index, InventoryProvider provider) {
    if (_isGeneratingBill ||
        index < 0 ||
        index >= _billDrafts.length ||
        _billDrafts[index].isSaved) {
      return;
    }

    _saveActiveBill(provider, detachCart: true);
    _billDrafts.select(index);
    _restoreBill(_billDrafts[index], provider);
    setState(() => _showCheckout = true);
  }

  void _returnToPendingBills() {
    final provider = Provider.of<InventoryProvider>(context, listen: false);
    _saveActiveBill(provider);
    setState(() => _showCheckout = false);
  }

  void _navigateHome() {
    if (_billDrafts.isNotEmpty) {
      prepareToLeaveCart();
    }
    widget.onNavigateHome?.call();
  }

  void _captureCurrentBill(
    BillCheckoutDraft draft,
    InventoryProvider provider, {
    bool detachCart = false,
  }) {
    draft.cartItems = detachCart
        ? provider.detachCartPreservingStock()
        : provider.cart.map((item) => item.copyWith()).toList();
    draft.billType = billType;
    draft.customerName = customerName.text;
    draft.phone = phone.text;
    draft.address = address.text;
    draft.salesPerson = salesPerson.text;
    draft.notes = notes.text;
    draft.discount = discountController.text;
    draft.gstIn = gstInController.text;
    draft.panNo = panNoController.text;
    draft.orderNumber = orderNumberController.text;
    draft.dcNumber = dcNumberController.text;
    draft.lrNumber = lrNumberController.text;
    draft.vehicleNumber = vehicleNumberController.text;
    draft.totalBoxes = totalBoxesController.text;
    draft.transport = transportController.text;
    draft.orderDateText = orderDateController.text;
    draft.dcDateText = dcDateController.text;
    draft.lrDateText = lrDateController.text;
    draft.dueDateText = dueDateController.text;
    draft.deliveryDate = deliveryDate;
    draft.orderDate = orderDate;
    draft.dcDate = dcDate;
    draft.lrDate = lrDate;
    draft.dueDate = dueDate;
    draft.selectedBankId = selectedBankId;
    draft.selectedDealerId = selectedDealerId;
    draft.selectedEmployeeId = _selectedEmployeeId;
    draft.gstEnabled = gstEnabled;
    draft.paymentMethod = paymentMethod;
    draft.type = type;
  }

  void _saveActiveBill(InventoryProvider provider, {bool detachCart = false}) {
    if (_billDrafts.isEmpty) return;
    final draft = _billDrafts[_billDrafts.activeIndex];
    if (!draft.isSaved) {
      _captureCurrentBill(draft, provider, detachCart: detachCart);
    } else if (detachCart) {
      provider.detachCartPreservingStock();
    }
  }

  void _restoreBill(BillCheckoutDraft draft, InventoryProvider provider) {
    billType = draft.billType;
    customerName.text = draft.customerName;
    phone.text = draft.phone;
    address.text = draft.address;
    salesPerson.text = draft.salesPerson;
    notes.text = draft.notes;
    discountController.text = draft.discount;
    gstInController.text = draft.gstIn;
    panNoController.text = draft.panNo;
    orderNumberController.text = draft.orderNumber;
    dcNumberController.text = draft.dcNumber;
    lrNumberController.text = draft.lrNumber;
    vehicleNumberController.text = draft.vehicleNumber;
    totalBoxesController.text = draft.totalBoxes;
    transportController.text = draft.transport;
    orderDateController.text = draft.orderDateText;
    dcDateController.text = draft.dcDateText;
    lrDateController.text = draft.lrDateText;
    dueDateController.text = draft.dueDateText;
    deliveryDate = draft.deliveryDate;
    orderDate = draft.orderDate;
    dcDate = draft.dcDate;
    lrDate = draft.lrDate;
    dueDate = draft.dueDate;
    selectedBankId = draft.selectedBankId;
    selectedDealerId = draft.selectedDealerId;
    _selectedEmployeeId = draft.selectedEmployeeId;
    gstEnabled = draft.gstEnabled;
    paymentMethod = draft.paymentMethod;
    type = draft.type;
    provider.replaceCartPreservingStock(draft.cartItems);
  }

  Future<void> _removeBill(int index, InventoryProvider provider) async {
    if (_isGeneratingBill ||
        index < 0 ||
        index >= _billDrafts.length ||
        _billDrafts[index].isSaved) {
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Remove bill?'),
        content: const Text('This will discard this customer bill draft.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    _saveActiveBill(provider, detachCart: true);
    final removed = _billDrafts.removeAt(index);
    provider.releaseReservedCartItems(removed.cartItems);
    if (_billDrafts.isNotEmpty) {
      _restoreBill(_billDrafts[_billDrafts.activeIndex], provider);
    } else {
      provider.replaceCartPreservingStock(const []);
    }
    setState(() => _showCheckout = false);
    if (_billDrafts.pendingBills.isEmpty) {
      _navigateHome();
    }
  }

  void _clearBillsAndExit(InventoryProvider provider) {
    if (_billDrafts.isEmpty) {
      provider.clearCart();
    } else {
      _saveActiveBill(provider, detachCart: true);
      for (final draft in _billDrafts.where((draft) => !draft.isSaved)) {
        provider.releaseReservedCartItems(draft.cartItems);
      }
      _billDrafts.clear();
      provider.replaceCartPreservingStock(const []);
    }
    setState(() => _showCheckout = false);
    _navigateHome();
  }

  String? _validateBillDraft(
    BillCheckoutDraft draft,
    InventoryProvider provider,
  ) {
    if (draft.cartItems.isEmpty) return 'Add at least one product.';
    if (draft.billType == BillType.b2c && draft.customerName.trim().isEmpty) {
      return 'Enter the customer name.';
    }
    if (draft.billType == BillType.b2b &&
        !provider.dealers.any(
          (dealer) => dealer.id == draft.selectedDealerId,
        )) {
      return 'Select a valid dealer.';
    }
    if (draft.phone.trim().isNotEmpty) {
      try {
        normalizeIndianMobileNumber(draft.phone);
      } on FormatException catch (error) {
        return error.message;
      }
    }
    if (draft.billType == BillType.b2b &&
        !Provider.of<BankProvider>(
          context,
          listen: false,
        ).banks.any((bank) => bank.id == draft.selectedBankId)) {
      return 'Select a valid bank.';
    }

    final discount = double.tryParse(draft.discount);
    if (discount == null || discount < 0) {
      return 'Enter a valid discount amount.';
    }
    final actualTotal = draft.cartItems.fold<double>(
      0,
      (total, item) => total + item.quantity * item.unitPrice,
    );
    final maxDiscount = draft.cartItems.fold<double>(0, (total, item) {
      final product = provider.getProductById(item.productId);
      return total + item.quantity * (product?.maxDiscount ?? 0);
    });
    if (discount > actualTotal || discount > maxDiscount) {
      return 'Discount exceeds the allowed amount for this bill.';
    }
    return null;
  }

  String _reserveInvoiceNumber(InventoryProvider provider) {
    final date = DateTime.now();
    final existingNumbers = {
      ...provider.sales.map((invoice) => invoice.invoiceNumber),
      ..._billDrafts
          .where((draft) => draft.invoiceNumber != null)
          .map((draft) => draft.invoiceNumber!),
    };
    var sequence = provider.sales.length + 1;
    String invoiceNumber;
    do {
      invoiceNumber =
          '${date.month.toString().padLeft(2, '0')}'
          '${date.year.toString().padLeft(2, '0')}-'
          '${sequence.toString().padLeft(5, '0')}';
      sequence++;
    } while (existingNumbers.contains(invoiceNumber));
    return invoiceNumber;
  }

  Future<void> _generateCurrentDraft(
    InventoryProvider provider,
    double total,
    double actualTotal,
    double discount,
    double subtotal,
    double gst,
  ) async {
    if (_isGeneratingBill || _billDrafts.isEmpty) return;
    final draft = _billDrafts[_billDrafts.activeIndex];
    if (draft.isSaved) return;

    _captureCurrentBill(draft, provider);
    draft.error = _validateBillDraft(draft, provider);
    if (draft.error != null) {
      setState(() {});
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(draft.error!)));
      return;
    }

    draft.invoiceId ??= FirebaseFirestore.instance
        .collection('invoices')
        .doc()
        .id;
    draft.invoiceNumber ??= _reserveInvoiceNumber(provider);
    setState(() => _isGeneratingBill = true);

    try {
      final result = await _generateBill(
        context,
        total,
        actualTotal,
        discount,
        subtotal,
        gst,
        launchWhatsApp: false,
        invoiceId: draft.invoiceId,
        invoiceNumber: draft.invoiceNumber,
      );
      final invoice = result.invoice;
      if (invoice == null) {
        draft.error = result.error ?? 'Invoice could not be saved.';
        return;
      }

      draft
        ..isSaved = true
        ..whatsAppLaunched = false
        ..error = null
        ..savedInvoice = invoice
        ..savedSubtotal = subtotal
        ..savedDiscount = discount
        ..savedGst = gst
        ..savedGrandTotal = total
        ..cartItems = [];
      final nextPendingIndex = _billDrafts.indexWhere(
        (pending) => !pending.isSaved,
      );
      if (nextPendingIndex >= 0) {
        _billDrafts.select(nextPendingIndex);
        _restoreBill(_billDrafts[nextPendingIndex], provider);
      }
      setState(() => _showCheckout = false);

      draft.whatsAppLaunched = await _shareBillToWhatsApp(
        invoice: invoice,
        subtotal: subtotal,
        discount: discount,
        gst: gst,
        grandTotal: total,
      );
      if (mounted && _billDrafts.pendingBills.isEmpty) {
        _navigateHome();
      }
    } catch (error) {
      draft.error = error.toString();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not generate this bill: $error')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isGeneratingBill = false);
      }
    }
  }

  Future<_BillGenerationResult> _generateBill(
    BuildContext context,
    double total,
    double actualtotal,
    double discount,
    double subtotal,
    double gst, {
    bool launchWhatsApp = true,
    bool showFeedback = true,
    String? invoiceId,
    String? invoiceNumber,
  }) async {
    final provider = Provider.of<InventoryProvider>(context, listen: false);
    final bankProvider = Provider.of<BankProvider>(context, listen: false);
    final employeeProvider = Provider.of<EmployeeProvider>(
      context,
      listen: false,
    );
    final businessOwnerProvider = context.read<BusinessOwnerProvider>();
    final businessOwner = businessOwnerProvider.currentOwner;
    final shopId = businessOwnerProvider.shopId;
    if (shopId == null || shopId.trim().isEmpty) {
      if (showFeedback) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Cannot generate a bill without an active Shop ID.'),
          ),
        );
      }
      return const _BillGenerationResult.failure(
        'Cannot generate a bill without an active Shop ID.',
      );
    }
    final now = DateTime.now();
    final currentDeliveryDate = DateTime(now.year, now.month, now.day);
    deliveryDate = currentDeliveryDate;
    final grandTotal = total;
    Employee? selectedEmployee;
    for (final employee in employeeProvider.employees) {
      if (employee.id == _selectedEmployeeId && employee.shopId == shopId) {
        selectedEmployee = employee;
        break;
      }
    }

    final enteredPhone = _customerPhoneForBill(provider);
    String customerPhone = '';
    if (enteredPhone.isNotEmpty) {
      try {
        customerPhone = normalizeIndianMobileNumber(enteredPhone);
      } on FormatException catch (error) {
        if (showFeedback && context.mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(error.message)));
        }
        return _BillGenerationResult.failure(error.message);
      }
    }

    final resolvedInvoiceId =
        invoiceId ??
        (_pendingInvoiceId ??= FirebaseFirestore.instance
            .collection('invoices')
            .doc()
            .id);
    final resolvedInvoiceNumber =
        invoiceNumber ??
        (_pendingInvoiceNumber ??= _reserveInvoiceNumber(provider));

    final invoice = Invoice(
      id: resolvedInvoiceId,
      invoiceNumber: resolvedInvoiceNumber,
      invoiceType: billType == BillType.b2b ? "B2B" : "B2C",
      billType: billType,
      customerName: billType == BillType.b2b
          ? provider.dealers
                .firstWhere((dealer) => dealer.id == selectedDealerId)
                .name
          : customerName.text,
      customerPhone: customerPhone,
      customerAddress: billType == BillType.b2c
          ? address.text
          : provider.dealers
                .firstWhere((dealer) => dealer.id == selectedDealerId)
                .address,
      gstNumber: billType == BillType.b2b
          ? provider.dealers
                .firstWhere((dealer) => dealer.id == selectedDealerId)
                .gstin
          : null,
      panNumber: billType == BillType.b2b
          ? provider.dealers
                .firstWhere((dealer) => dealer.id == selectedDealerId)
                .pan
          : null,
      orderNumber: billType == BillType.b2b ? orderNumberController.text : null,
      dcNumber: billType == BillType.b2b ? dcNumberController.text : null,
      lrNumber: billType == BillType.b2b ? lrNumberController.text : null,
      vehicleNumber: billType == BillType.b2b
          ? vehicleNumberController.text
          : null,
      orderDate: billType == BillType.b2b ? orderDate : null,
      dcDate: billType == BillType.b2b ? dcDate : null,
      dueDate: billType == BillType.b2b ? dueDate : null,
      lrDate: billType == BillType.b2b ? lrDate : null,
      totalBoxes: billType == BillType.b2b ? totalBoxesController.text : null,
      transport: billType == BillType.b2b ? transportController.text : null,
      notes: billType == BillType.b2c ? notes.text : null,
      shopId: shopId,
      type: type,
      selectedBankId: billType == BillType.b2b ? selectedBankId : null,
      items: provider.cart.map((purchaseItem) {
        final product = provider.getProductById(purchaseItem.productId);
        return InvoiceItem(
          product: product as Product,
          productId: purchaseItem.productId,
          productName: product.name,
          sellingPrice: purchaseItem.unitPrice,
          quantity: purchaseItem.quantity,
          discount: 0,
        );
      }).toList(),
      discount: discount,
      gst: gstEnabled ? gst : 0,
      paymentMethod: paymentMethod,
      deliveryDate: deliveryDate,
      salesPerson: salesPerson.text,
      employeeId: selectedEmployee?.id,
      employeeName: selectedEmployee?.name,
      date: now,
    );

    final salesInvoice = SalesInvoice(
      id: invoice.id,
      invoiceNumber: invoice.invoiceNumber,
      customerName: invoice.customerName,
      customerPhone: invoice.customerPhone,
      date: invoice.date,
      items: invoice.items,
      billType: invoice.billType,
      invoiceType: invoice.invoiceType,
      grandTotal: total,
      totalItems: provider.cart.fold(0, (sum, i) => sum + i.quantity),
      deliveryDate: deliveryDate,
      paymentMode: paymentMethod.toLowerCase() == "cash"
          ? PaymentMode.cash
          : paymentMethod.toLowerCase() == "card"
          ? PaymentMode.credit
          : PaymentMode.upi,
      shopId: shopId,
      employeeId: selectedEmployee?.id,
      employeeName: selectedEmployee?.name,
    );

    try {
      await saveInvoiceToFirestore(
        invoice,
        shopId: shopId,
        actualTotal: actualtotal,
        subtotal: subtotal,
        grandTotal: grandTotal,
      );
    } catch (error) {
      final failureMessage = switch (error) {
        InvoiceSaveFailure() => error.message,
        StateError() => error.message.toString(),
        _ => 'Unable to save the bill. Please try again later.',
      };
      if (showFeedback && context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(failureMessage)));
      }
      return _BillGenerationResult.failure(failureMessage);
    }

    if (invoiceId == null) {
      _pendingInvoiceId = null;
      _pendingInvoiceNumber = null;
    }
    try {
      await provider.addSalesInvoice(salesInvoice);
    } catch (error) {
      debugPrint(
        'Bill was saved, but the local sales cache update failed: $error',
      );
    }
    provider.clearCartAfterBill();

    if (showFeedback && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Bill generated and saved.')),
      );
    }

    try {
      if (billType == BillType.b2c) {
        await generateB2CPdf(
          invoice,
          actualtotal,
          discount,
          gst,
          grandTotal,
          businessOwner: businessOwner,
        );
      } else {
        final bank = bankProvider.banks.firstWhere(
          (bank) => bank.id == selectedBankId,
        );
        await generateB2BPdf(
          invoice,
          bank,
          actualtotal,
          discount,
          gst,
          grandTotal,
          businessOwner: businessOwner,
        );
      }
    } catch (error) {
      debugPrint('Bill was saved, but PDF generation failed: $error');
      if (showFeedback && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Bill was saved, but its PDF could not be generated.',
            ),
          ),
        );
      }
    }

    if (launchWhatsApp) {
      await _shareBillToWhatsApp(
        invoice: invoice,
        subtotal: subtotal,
        discount: discount,
        gst: gst,
        grandTotal: total,
      );
    }
    return _BillGenerationResult.success(invoice);
  }

  Future<bool> _shareBillToWhatsApp({
    required Invoice invoice,
    required double subtotal,
    required double discount,
    required double gst,
    required double grandTotal,
  }) async {
    if (invoice.customerPhone.trim().isEmpty) {
      await _showWhatsAppUnavailable(
        'Your invoice is saved, but this customer has no phone number for WhatsApp.',
      );
      return false;
    }
    final message = buildBillDetailsWhatsAppMessage(
      invoice: invoice,
      subtotal: subtotal,
      discount: discount,
      gst: gst,
      grandTotal: grandTotal,
    );

    try {
      if (Platform.isAndroid) {
        final installedApps = await getInstalledWhatsAppApps();
        if (installedApps.isEmpty) {
          await _showWhatsAppUnavailable(
            'Neither WhatsApp nor WhatsApp Business is installed. '
            'Your invoice is saved.',
          );
          return false;
        }

        final selectedApp = installedApps.length == 1
            ? installedApps.single
            : await _chooseWhatsAppApp(installedApps);
        if (selectedApp == null) return false;

        await openWhatsAppApp(
          selectedApp,
          buildWhatsAppAppChatUri(
            customerPhone: invoice.customerPhone,
            message: message,
          ),
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Opened ${selectedApp.label} with the customer and bill details.',
              ),
            ),
          );
        }
        return true;
      }

      final launched = await launchUrl(
        buildWhatsAppClickToChatUri(
          customerPhone: invoice.customerPhone,
          message: message,
        ),
        mode: LaunchMode.externalApplication,
      );
      if (!launched) {
        await _showWhatsAppUnavailable(
          'WhatsApp could not open the customer chat. Your invoice is saved.',
        );
        return false;
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'WhatsApp opened with the customer and bill details.',
            ),
          ),
        );
      }
      return launched;
    } catch (error) {
      await _showWhatsAppUnavailable(
        'Unable to open the WhatsApp customer chat: $error',
      );
      return false;
    }
  }

  String _customerPhoneForBill(InventoryProvider provider) {
    if (billType != BillType.b2b) return phone.text.trim();
    final Dealer? dealer = provider.dealers.cast<Dealer?>().firstWhere(
      (dealer) => dealer?.id == selectedDealerId,
      orElse: () => null,
    );
    final dealerPhone = dealer?.phone.toString().trim() ?? '';
    return dealerPhone.isNotEmpty ? dealerPhone : phone.text.trim();
  }

  Future<WhatsAppApp?> _chooseWhatsAppApp(Set<WhatsAppApp> installedApps) {
    if (!mounted) return Future.value(null);

    return showDialog<WhatsAppApp>(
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
  }

  Future<void> _showWhatsAppUnavailable(String message) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('WhatsApp unavailable'),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  // Future<void> saveInvoiceToFirestore(Invoice invoice, String pdfUrl) async {
  //   try {
  //     await FirebaseFirestore.instance
  //         .collection('invoices')   // ← same collection the webhook queries
  //         .doc(invoice.id)
  //         .set({
  //       'invoiceNumber': invoice.invoiceNumber,
  //       'customerName': invoice.customerName,
  //       'customerPhone': invoice.customerPhone,
  //       'invoiceType': invoice.invoiceType,
  //       'date': Timestamp.fromDate(invoice.date),
  //       'grandTotal': invoice.items.fold(
  //         0.0,
  //             (sum, item) => sum + item.sellingPrice * item.quantity,
  //       ),
  //       'pdfUrl': pdfUrl,
  //       'items': invoice.items
  //           .map((item) => {
  //         'productId': item.productId,
  //         'productName': item.productName,
  //         'price': item.sellingPrice,
  //         'quantity': item.quantity,
  //       })
  //           .toList(),
  //
  //       // ── WhatsApp delivery tracking fields ──────────────
  //       // The Firebase Function will fill gupshupMessageId after
  //       // calling Gupshup. The webhook will then update whatsappStatus
  //       // as the message progresses through delivery states.
  //       'gupshupMessageId': null,          // filled by Cloud Function
  //       'whatsappStatus': 'pending',        // pending → submitted → enqueued → sent → delivered → read
  //       'whatsappPhone': invoice.customerPhone,
  //       'whatsappSentAt': null,             // filled by Cloud Function
  //     });
  //   } catch (e) {
  //     debugPrint("Firestore Error: $e");
  //     if (context.mounted) {
  //       ScaffoldMessenger.of(context)
  //           .showSnackBar(SnackBar(content: Text("Firestore error: $e")));
  //     }
  //   }
  // }

  Future<void> saveInvoiceToFirestore(
    Invoice invoice, {
    required String shopId,
    required double actualTotal,
    required double subtotal,
    required double grandTotal,
  }) async {
    try {
      final payload = buildCreateInvoiceCallableRequest(
        invoice: invoice,
        shopId: shopId,
        actualTotal: actualTotal,
        subtotal: subtotal,
        grandTotal: grandTotal,
      );
      final invoicePayload = Map<String, dynamic>.from(
        payload['invoice'] as Map,
      );
      await FirestoreInvoiceTransactions.createSalesInvoice(
        shopId: shopId,
        invoiceId: invoice.id,
        payload: invoicePayload,
      );
    } catch (e) {
      debugPrint("Firestore Error: $e");
      rethrow;
    }
  }
}

class DottedDivider extends StatelessWidget {
  final double height;
  final Color color;
  final double dashWidth;

  const DottedDivider({
    super.key,
    this.height = 1,
    this.color = Colors.grey,
    this.dashWidth = 5.0,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final boxWidth = constraints.constrainWidth();
          final dashHeight = height;
          final dashCount = (boxWidth / (2 * dashWidth)).floor();
          return Flex(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            direction: Axis.horizontal,
            children: List.generate(dashCount, (_) {
              return SizedBox(
                width: dashWidth,
                height: dashHeight,
                child: DecoratedBox(decoration: BoxDecoration(color: color)),
              );
            }),
          );
        },
      ),
    );
  }
}

class _BillGenerationResult {
  const _BillGenerationResult.success(this.invoice) : error = null;

  const _BillGenerationResult.failure(this.error) : invoice = null;

  final Invoice? invoice;
  final String? error;
}
