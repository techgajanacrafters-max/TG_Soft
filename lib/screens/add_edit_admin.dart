import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:tgsoft/providers/admin_provider.dart';
import 'package:tgsoft/themeData/colors.dart';
import 'package:provider/provider.dart';

import '../models/admin.dart';

class AddEditAdmin extends StatefulWidget {
  final Admin? admin;

  const AddEditAdmin({super.key, this.admin});

  @override
  State<AddEditAdmin> createState() => _AddEditAdminState();
}

class _AddEditAdminState extends State<AddEditAdmin> {
  final _formKey = GlobalKey<FormState>();

  late TextEditingController adminNameController;
  late TextEditingController adminEmailController;
  late TextEditingController adminPhoneController;
  late TextEditingController adminPanController;
  late TextEditingController adminGstController;
  late TextEditingController adminAddressController;

  File? _selectedImage;
  final ImagePicker _picker = ImagePicker();

  @override
  void initState() {
    super.initState();

    adminNameController = TextEditingController(text: widget.admin?.name ?? "");
    adminEmailController = TextEditingController(
      text: widget.admin?.email ?? "",
    );
    adminPhoneController = TextEditingController(
      text: widget.admin?.phone ?? "",
    );
    adminPanController = TextEditingController(text: widget.admin?.pan ?? "");
    adminGstController = TextEditingController(text: widget.admin?.gstin ?? "");
    adminAddressController = TextEditingController(
      text: widget.admin?.address ?? "",
    );

    if (widget.admin?.imagePath != null &&
        widget.admin!.imagePath!.isNotEmpty) {
      _selectedImage = File(widget.admin!.imagePath!);
    }
  }

  Future<void> _pickImage() async {
    final pickedFile = await _picker.pickImage(source: ImageSource.gallery);

    if (pickedFile != null) {
      setState(() {
        _selectedImage = File(pickedFile.path);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<AdminProvider>(context, listen: false);

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: const Text("Add/Edit Admin"),
        centerTitle: true,
        flexibleSpace: AppbarWidget(),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _formKey,
          child: Column(
            children: [
              Center(
                child: GestureDetector(
                  onTap: _pickImage,
                  child: CircleAvatar(
                    radius: 55,
                    backgroundColor: Colors.grey.shade300,
                    backgroundImage: _selectedImage != null
                        ? FileImage(_selectedImage!)
                        : null,
                    child: _selectedImage == null
                        ? const Icon(
                            Icons.camera_alt,
                            size: 40,
                            color: Colors.white,
                          )
                        : null,
                  ),
                ),
              ),
              const SizedBox(height: 20),
              TextFormField(
                controller: adminNameController,
                decoration: InputDecoration(
                  labelText: "Name",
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
                controller: adminEmailController,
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
              const SizedBox(height: 20),
              TextFormField(
                controller: adminPhoneController,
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
              const SizedBox(height: 20),
              TextFormField(
                controller: adminPanController,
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
              TextFormField(
                controller: adminGstController,
                decoration: InputDecoration(
                  labelText: "GST-In",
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
                controller: adminAddressController,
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
              const SizedBox(height: 20),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.brand500,
                ),
                onPressed: () {
                  if (_formKey.currentState!.validate()) {
                    if (widget.admin == null) {
                      provider.addAdmin(
                        Admin(
                          id: DateTime.now().millisecondsSinceEpoch.toString(),
                          name: adminNameController.text,
                          email: adminEmailController.text,
                          phone: adminPhoneController.text,
                          pan: adminPanController.text,
                          gstin: adminGstController.text,
                          address: adminAddressController.text,
                          imagePath: _selectedImage?.path,
                        ),
                      );
                    } else {
                      provider.updateAdmin(
                        widget.admin!.copyWith(
                          name: adminNameController.text,
                          email: adminEmailController.text,
                          phone: adminPhoneController.text,
                          pan: adminPanController.text,
                          gstin: adminGstController.text,
                          address: adminAddressController.text,
                          imagePath: _selectedImage?.path,
                        ),
                      );
                    }

                    Navigator.pop(context);
                  }
                },
                child: Text(
                  widget.admin == null ? "Add Admin" : "Update Admin",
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
