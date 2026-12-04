import 'package:flutter/material.dart';
import 'package:tgsoft/themeData/colors.dart';
import 'package:provider/provider.dart';

import '../models/bank.dart';
import '../providers/bank_provider.dart';

class AddEditBankPage extends StatefulWidget {
  final Bank? bank;

  const AddEditBankPage({super.key, this.bank});

  @override
  State<AddEditBankPage> createState() => _AddEditBankPageState();
}

class _AddEditBankPageState extends State<AddEditBankPage> {
  final _formKey = GlobalKey<FormState>();

  late TextEditingController holderController;
  late TextEditingController accountController;
  late TextEditingController ifscController;
  late TextEditingController bankNameController;
  late TextEditingController branchNameController;

  @override
  void initState() {
    super.initState();

    holderController = TextEditingController(
      text: widget.bank?.holderName ?? "",
    );
    accountController = TextEditingController(
      text: widget.bank?.accountNumber ?? "",
    );
    ifscController = TextEditingController(text: widget.bank?.ifscCode ?? "");
    bankNameController = TextEditingController(
      text: widget.bank?.bankName ?? "",
    );
    branchNameController = TextEditingController(
      text: widget.bank?.branchName ?? "",
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<BankProvider>(context, listen: false);

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        flexibleSpace: AppbarWidget(),
        centerTitle: true,
        title: Text(widget.bank == null ? "Add Bank" : "Edit Bank"),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _formKey,
          child: Column(
            children: [
              TextFormField(
                controller: bankNameController,
                decoration: InputDecoration(
                  labelText: "Bank Name",
                  enabledBorder: OutlineInputBorder(
                    borderSide: const BorderSide(
                      color: Colors.grey,
                      width: 1.0,
                    ),
                    borderRadius: BorderRadius.circular(8.0),
                  ),
                ),
                validator: (val) => val!.isEmpty ? "Required" : null,
              ),
              const SizedBox(height: 20),
              TextFormField(
                controller: branchNameController,
                decoration: InputDecoration(
                  labelText: "Branch Name",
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
              TextFormField(
                controller: holderController,
                decoration: InputDecoration(
                  labelText: "Account Holder Name",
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
              TextFormField(
                controller: accountController,
                decoration: InputDecoration(
                  labelText: "Account Number",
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
              TextFormField(
                controller: ifscController,
                decoration: InputDecoration(
                  labelText: "IFSC Code",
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
                onPressed: () {
                  if (_formKey.currentState!.validate()) {
                    if (widget.bank == null) {
                      provider.addBank(
                        Bank(
                          id: DateTime.now().millisecondsSinceEpoch.toString(),
                          holderName: holderController.text,
                          accountNumber: accountController.text,
                          ifscCode: ifscController.text,
                          bankName: bankNameController.text,
                          branchName: branchNameController.text,
                        ),
                      );
                    } else {
                      provider.updateBank(
                        widget.bank!.copyWith(
                          holderName: holderController.text,
                          accountNumber: accountController.text,
                          ifscCode: ifscController.text,
                          bankName: bankNameController.text,
                          branchName: branchNameController.text,
                        ),
                      );
                    }

                    Navigator.pop(context);
                  }
                },
                child: Text(
                  widget.bank == null ? "Add Bank" : "Update Bank",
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
