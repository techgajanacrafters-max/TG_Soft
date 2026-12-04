import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/product.dart';
import '../../models/dealer.dart';
import '../../models/purchase_invoice.dart';
import '../../models/purchase_item.dart';
import '../../models/payment_terms.dart';
import '../../providers/inventory_provider.dart';
import '../widgets/product_image.dart';

import 'package:tgsoft/themeData/colors.dart';

class AddPurchaseScreen extends StatefulWidget {
  final PurchaseInvoice? existingInvoice;

  const AddPurchaseScreen({super.key, this.existingInvoice});

  @override
  State<AddPurchaseScreen> createState() => _AddPurchaseScreenState();
}

class _AddPurchaseScreenState extends State<AddPurchaseScreen> {
  final invoiceNumberController = TextEditingController();

  Dealer? selectedDealer;
  PaymentTerms paymentTerms = PaymentTerms.cash();
  DateTime invoiceDate = DateTime.now();

  List<PurchaseItem> items = [];

  bool get isEdit => widget.existingInvoice != null;

  bool _showNewProductForm = false;

  final _newNameCtrl = TextEditingController();
  final _newCodeCtrl = TextEditingController();
  final _newBrandCtrl = TextEditingController();
  final _newCategoryCtrl = TextEditingController();
  final _newCostCtrl = TextEditingController();
  final _newSellingCtrl = TextEditingController();
  final _newQtyCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();

    if (isEdit) {
      final invoice = widget.existingInvoice!;

      invoiceDate = invoice.invoiceDate;
      paymentTerms = invoice.paymentTerms;

      invoiceNumberController.text = widget.existingInvoice!.invoiceNumber;
      // selectedDealerId = invoice.dealerId;

      // Copy items safely
      items = invoice.items.map((e) => e.copyWith()).toList();
    }
  }

  @override
  void dispose() {
    _newNameCtrl.dispose();
    _newCodeCtrl.dispose();
    _newBrandCtrl.dispose();
    _newCategoryCtrl.dispose();
    _newCostCtrl.dispose();
    _newSellingCtrl.dispose();
    _newQtyCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<InventoryProvider>(context);
    final dealers = provider.dealers;
    final products = provider.products;
    if (isEdit && selectedDealer == null) {
      selectedDealer = dealers.firstWhere(
        (d) => d.id == widget.existingInvoice!.dealerId,
        orElse: () => dealers.first,
      );
    }

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        centerTitle: true,
        title: Text(isEdit ? "Edit Purchase Invoice" : "Add Purchase Invoice"),
        flexibleSpace: AppbarWidget(),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: ListView(
          children: [
            // ------------------------------
            // Select Dealer
            // ------------------------------
            DropdownButtonFormField<Dealer>(
              decoration: InputDecoration(
                labelText: "Select Dealer",
                enabledBorder: OutlineInputBorder(
                  borderSide: const BorderSide(color: Colors.grey, width: 1.0),
                  borderRadius: BorderRadius.circular(8.0),
                ),
              ),
              items: dealers
                  .map(
                    (dealer) => DropdownMenuItem(
                      value: dealer,
                      child: Text(dealer.name),
                    ),
                  )
                  .toList(),
              initialValue: selectedDealer,
              onChanged: (dealer) => setState(() {
                selectedDealer = dealer;
              }),
              validator: (value) =>
                  value == null ? "Please select a dealer" : null,
            ),
            const SizedBox(height: 20),

            TextField(
              controller: invoiceNumberController,
              decoration: InputDecoration(
                labelText: "Invoice Number",
                enabledBorder: OutlineInputBorder(
                  borderSide: const BorderSide(color: Colors.grey, width: 1.0),
                  borderRadius: BorderRadius.circular(8.0),
                ),
              ),
            ),

            const SizedBox(height: 20),

            // Products header with + toggle
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  "Products",
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Row(
                  children: [
                    TextButton.icon(
                      onPressed: () async {
                        final selected = await _showProductPicker(
                          context,
                          products,
                        );
                        if (!context.mounted || selected == null) return;
                        final qty = await _showQuantityDialog(context);
                        if (qty != null && qty > 0) {
                          setState(() {
                            items.add(
                              PurchaseItem(
                                productId: selected.id,
                                quantity: qty,
                                unitPrice: selected.costPrice,
                                gstPercentage: 0,
                                total: selected.costPrice * qty,
                              ),
                            );
                          });
                        }
                      },
                      icon: const Icon(Icons.search, size: 18),
                      label: const Text("Existing"),
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.brand500,
                      ),
                    ),
                    IconButton(
                      onPressed: () => setState(
                        () => _showNewProductForm = !_showNewProductForm,
                      ),
                      icon: AnimatedRotation(
                        turns: _showNewProductForm ? 0.125 : 0,
                        // 45deg when open
                        duration: const Duration(milliseconds: 200),
                        child: const Icon(
                          Icons.add_circle,
                          color: AppColors.brand500,
                          size: 28,
                        ),
                      ),
                      tooltip: "Add New Product",
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 8),

            // Expandable new product form
            AnimatedSize(
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeInOut,
              child: _showNewProductForm
                  ? Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppColors.brand50,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppColors.brand300),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text(
                                "New Product",
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                ),
                              ),
                              GestureDetector(
                                onTap: () =>
                                    setState(() => _showNewProductForm = false),
                                child: const Icon(
                                  Icons.keyboard_arrow_up,
                                  color: AppColors.brand500,
                                ),
                              ),
                            ],
                          ),
                          const Divider(),
                          const SizedBox(height: 6),
                          _inlineField(_newNameCtrl, "Product Name *"),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: _inlineField(_newCodeCtrl, "Code"),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _inlineField(_newBrandCtrl, "Brand"),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          _inlineField(_newCategoryCtrl, "Category"),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: _inlineField(
                                  _newCostCtrl,
                                  "Cost Price",
                                  isNumber: true,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _inlineField(
                                  _newSellingCtrl,
                                  "Selling Price",
                                  isNumber: true,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          _inlineField(
                            _newQtyCtrl,
                            "Purchase Qty",
                            isNumber: true,
                          ),
                          const SizedBox(height: 12),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.brand500,
                              ),
                              onPressed: _saveNewProductInline,
                              icon: const Icon(
                                Icons.check,
                                color: Colors.white,
                                size: 18,
                              ),
                              label: const Text(
                                "Add to Invoice",
                                style: TextStyle(color: Colors.white),
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  : const SizedBox.shrink(),
            ),

            // ------------------------------
            // Select Products and Quantity
            // ------------------------------
            // Text("Products", style: Theme.of(context).textTheme.titleMedium),
            // const SizedBox(height: 10),
            ...items.map((item) {
              final product =
                  Provider.of<InventoryProvider>(
                    context,
                    listen: false,
                  ).products.firstWhere(
                    (p) => p.id == item.productId,
                    orElse: () => Product.empty(),
                  );

              return Card(
                margin: const EdgeInsets.symmetric(vertical: 6),
                shape: RoundedRectangleBorder(
                  side: BorderSide(color: AppColors.brand400, width: 1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: ListTile(
                  leading: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: ProductImage(
                      imagePath: product.imagePath,
                      width: 50,
                      height: 50,
                    ),
                  ),

                  title: Text(
                    product.name,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),

                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text("Qty: ${item.quantity}"),
                      Text("Unit: ₹${item.unitPrice.toStringAsFixed(2)}"),
                      Text(
                        "Total: ₹${(item.unitPrice * item.quantity).toStringAsFixed(2)}",
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),

                  trailing: IconButton(
                    icon: const Icon(Icons.delete, color: AppColors.error),
                    onPressed: () {
                      setState(() {
                        items.remove(item);
                      });
                    },
                  ),
                ),
              );
            }),

            const SizedBox(height: 20),

            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.grey.shade100,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.brand900, width: 1),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    "Subtotal: ₹${items.fold<double>(0, (sum, item) => sum + (item.unitPrice * item.quantity)).toStringAsFixed(2)}",
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 20),
            ElevatedButton(
              onPressed: _savePurchase,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.brand500,
              ),
              child: const Text(
                "Save Purchase Invoice",
                style: TextStyle(color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _saveNewProductInline() async {
    if (_newNameCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text("Product name is required")));
      return;
    }

    final qty = int.tryParse(_newQtyCtrl.text) ?? 0;
    if (qty <= 0) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text("Enter a valid quantity")));
      return;
    }

    final product = Product(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      name: _newNameCtrl.text.trim(),
      code: _newCodeCtrl.text.trim(),
      brand: _newBrandCtrl.text.trim().toUpperCase(),
      category: _newCategoryCtrl.text.trim().toUpperCase(),
      subcategory: '',
      description: '',
      costPrice: double.tryParse(_newCostCtrl.text) ?? 0,
      sellingPrice: double.tryParse(_newSellingCtrl.text) ?? 0,
      quantity: 0,
      lowStockLimit: 0,
      hsnCode: '',
      imagePath: null,
    );

    // Save to inventory
    late final Product savedProduct;
    try {
      savedProduct = await Provider.of<InventoryProvider>(
        context,
        listen: false,
      ).addProduct(product);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Unable to add product: $error')));
      return;
    }

    // Add to purchase
    if (!mounted) return;
    setState(() {
      items.add(
        PurchaseItem(
          productId: savedProduct.id,
          quantity: qty,
          unitPrice: savedProduct.costPrice,
          gstPercentage: 0,
          total: savedProduct.costPrice * qty,
        ),
      );

      // Clear fields and collapse
      _newNameCtrl.clear();
      _newCodeCtrl.clear();
      _newBrandCtrl.clear();
      _newCategoryCtrl.clear();
      _newCostCtrl.clear();
      _newSellingCtrl.clear();
      _newQtyCtrl.clear();
      _showNewProductForm = false;
    });
  }

  Widget _inlineField(
    TextEditingController ctrl,
    String label, {
    bool isNumber = false,
  }) {
    return TextField(
      controller: ctrl,
      keyboardType: isNumber ? TextInputType.number : TextInputType.text,
      decoration: InputDecoration(
        labelText: label,
        isDense: true,
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
        enabledBorder: OutlineInputBorder(
          borderSide: const BorderSide(color: AppColors.brand500, width: 1),
          borderRadius: BorderRadius.circular(8),
        ),
      ),
    );
  }

  Future<Product?> _showProductPicker(
    BuildContext context,
    List<Product> products,
  ) async {
    return showDialog<Product>(
      context: context,
      builder: (_) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.6,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  "Select Product",
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
              ),

              const Divider(height: 1),

              Expanded(
                // child: ListView(
                //   children: const [
                //     ListTile(title: Text("Test 1")),
                //     ListTile(title: Text("Test 2")),
                //   ],
                // ),
                child: ListView.builder(
                  itemCount: products.length,
                  itemBuilder: (_, index) {
                    final p = products[index];
                    return ListTile(
                      leading: ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: ProductImage(
                          imagePath: p.imagePath,
                          width: 40,
                          height: 40,
                        ),
                      ),
                      title: Text(p.name),
                      subtitle: Text(
                        "Cost: ₹${p.costPrice.toStringAsFixed(2)}",
                      ),
                      onTap: () => Navigator.pop(context, p),
                    );
                  },
                ),
              ),

              const Divider(height: 1),

              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text("Cancel"),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<int?> _showQuantityDialog(BuildContext context) async {
    final qtyController = TextEditingController();
    return showDialog<int>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text("Enter Quantity"),
        content: TextField(
          controller: qtyController,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(hintText: "Quantity"),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text("Cancel"),
          ),
          TextButton(
            onPressed: () {
              final qty = int.tryParse(qtyController.text);
              Navigator.pop(context, qty);
            },
            child: const Text("OK"),
          ),
        ],
      ),
    );
  }

  Future<void> _savePurchase() async {
    if (selectedDealer == null || items.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Please select dealer and products")),
      );
      return;
    }

    final subtotal = items.fold<double>(
      0,
      (sum, item) => sum + (item.unitPrice * item.quantity),
    );

    final invoice = PurchaseInvoice(
      id: isEdit
          ? widget.existingInvoice!.id
          : DateTime.now().millisecondsSinceEpoch.toString(),
      invoiceNumber: isEdit
          ? widget.existingInvoice!.invoiceNumber
          : invoiceNumberController.text.isNotEmpty
          ? invoiceNumberController.text
          : "INV-${DateTime.now().millisecondsSinceEpoch}",
      dealerId: selectedDealer!.id,
      dealerName: selectedDealer!.name,
      invoiceDate: invoiceDate,
      items: items,
      subtotal: subtotal,
      gstAmount: 0,
      total: subtotal,
      isGst: false,
      paymentTerms: paymentTerms,
    );

    try {
      final provider = Provider.of<InventoryProvider>(context, listen: false);
      if (isEdit) {
        await provider.updatePurchase(invoice, widget.existingInvoice!);
      } else {
        await provider.addPurchase(invoice);
      }

      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Unable to save purchase: $error')),
      );
    }
  }
}
