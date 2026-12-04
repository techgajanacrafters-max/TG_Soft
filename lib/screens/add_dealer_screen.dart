import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/dealer.dart';
import '../models/payment_terms.dart';
import '../providers/inventory_provider.dart';

import 'package:tgsoft/themeData/colors.dart';

class AddDealerScreen extends StatefulWidget {
  final Dealer? dealer;

  const AddDealerScreen({super.key, this.dealer});

  @override
  State<AddDealerScreen> createState() => _AddDealerScreenState();
}

class _AddDealerScreenState extends State<AddDealerScreen> {
  final _formKey = GlobalKey<FormState>();

  final nameController = TextEditingController();
  final phoneController = TextEditingController();
  final emailController = TextEditingController();
  final addressController = TextEditingController();
  final gstController = TextEditingController();
  final panController = TextEditingController();

  bool get isEdit => widget.dealer != null;

  @override
  void initState() {
    super.initState();

    // 🔥 If editing, preload data
    if (isEdit) {
      nameController.text = widget.dealer!.name;
      phoneController.text = widget.dealer!.phone;
      emailController.text = widget.dealer!.email;
      addressController.text = widget.dealer!.address;
      gstController.text = widget.dealer!.gstin;
      panController.text = widget.dealer!.pan ?? '';
    }
  }

  Future<void> _saveDealer() async {
    if (_formKey.currentState!.validate()) {
      final provider = Provider.of<InventoryProvider>(context, listen: false);

      if (isEdit) {
        // ---------------- UPDATE ----------------
        widget.dealer!
          ..name = nameController.text
          ..phone = phoneController.text
          ..email = emailController.text
          ..address = addressController.text
          ..gstin = gstController.text
          ..pan = panController.text;

        await provider.updateDealer(widget.dealer!);
      } else {
        // ---------------- ADD ----------------
        final dealer = Dealer(
          id: DateTime.now().millisecondsSinceEpoch.toString(),
          name: nameController.text,
          phone: phoneController.text,
          email: emailController.text,
          address: addressController.text,
          gstin: gstController.text,
          pan: panController.text,
          paymentTerms: PaymentTerms.cash(),
        );

        await provider.addDealer(dealer);
      }

      Navigator.pop(context);
    }
  }

  @override
  void dispose() {
    nameController.dispose();
    phoneController.dispose();
    emailController.dispose();
    addressController.dispose();
    gstController.dispose();
    panController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: Text(isEdit ? "Edit Dealer" : "Add Dealer"),
        centerTitle: true,
        flexibleSpace: AppbarWidget(),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _formKey,
          child: ListView(
            children: [
              TextFormField(
                controller: nameController,
                decoration: InputDecoration(
                  labelText: "Dealer Name",
                  enabledBorder: OutlineInputBorder(
                    borderSide: const BorderSide(
                      color: Colors.grey,
                      width: 1.0,
                    ),
                    borderRadius: BorderRadius.circular(8.0),
                  ),
                ),
                validator: (value) =>
                    value == null || value.isEmpty ? "Required" : null,
              ),
              SizedBox(height: 20),
              TextFormField(
                controller: phoneController,
                decoration: InputDecoration(
                  labelText: "Phone",
                  enabledBorder: OutlineInputBorder(
                    borderSide: const BorderSide(
                      color: Colors.grey,
                      width: 1.0,
                    ),
                    borderRadius: BorderRadius.circular(8.0),
                  ),
                ),
              ),
              SizedBox(height: 20),
              TextFormField(
                controller: emailController,
                decoration: InputDecoration(
                  labelText: "Email",
                  enabledBorder: OutlineInputBorder(
                    borderSide: const BorderSide(
                      color: Colors.grey,
                      width: 1.0,
                    ),
                    borderRadius: BorderRadius.circular(8.0),
                  ),
                ),
              ),
              SizedBox(height: 20),
              TextFormField(
                controller: addressController,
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
              SizedBox(height: 20),
              TextFormField(
                controller: gstController,
                decoration: InputDecoration(
                  labelText: "GST-IN",
                  enabledBorder: OutlineInputBorder(
                    borderSide: const BorderSide(
                      color: Colors.grey,
                      width: 1.0,
                    ),
                    borderRadius: BorderRadius.circular(8.0),
                  ),
                ),
              ),
              SizedBox(height: 20),
              TextFormField(
                controller: panController,
                decoration: InputDecoration(
                  labelText: "PAN",
                  enabledBorder: OutlineInputBorder(
                    borderSide: const BorderSide(
                      color: Colors.grey,
                      width: 1.0,
                    ),
                    borderRadius: BorderRadius.circular(8.0),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.brand500,
                ),
                onPressed: () async {
                  await _saveDealer();
                },
                child: Text(
                  isEdit ? "Update Dealer" : "Save Dealer",
                  style: TextStyle(color: Colors.white),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
