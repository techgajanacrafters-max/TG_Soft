import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:tgsoft/themeData/colors.dart';
import 'package:provider/provider.dart';

import '../models/product.dart';
import '../providers/inventory_provider.dart';

class EditProductScreen extends StatefulWidget {
  final Product product;

  const EditProductScreen({super.key, required this.product});

  @override
  State<EditProductScreen> createState() => _EditProductScreenState();
}

class _EditProductScreenState extends State<EditProductScreen> {
  late TextEditingController nameController;
  late TextEditingController codeController;
  late TextEditingController categoryController;
  late TextEditingController subcategoryController;
  late TextEditingController brandController;
  late TextEditingController descriptionController;
  late TextEditingController costPriceController;
  late TextEditingController sellingController;
  late TextEditingController quantityController;
  late TextEditingController lowStockController;
  late TextEditingController hsnController;
  late TextEditingController maxDiscountController;

  File? _selectedImage;
  final ImagePicker _picker = ImagePicker();

  @override
  void initState() {
    super.initState();

    nameController = TextEditingController(text: widget.product.name);
    codeController = TextEditingController(text: widget.product.code);
    categoryController = TextEditingController(text: widget.product.category);
    subcategoryController = TextEditingController(
      text: widget.product.subcategory,
    );
    brandController = TextEditingController(text: widget.product.brand);
    descriptionController = TextEditingController(
      text: widget.product.description,
    );
    costPriceController = TextEditingController(
      text: widget.product.costPrice.toString(),
    );
    sellingController = TextEditingController(
      text: widget.product.sellingPrice.toString(),
    );
    quantityController = TextEditingController(
      text: widget.product.quantity.toString(),
    );
    lowStockController = TextEditingController(
      text: widget.product.lowStockLimit.toString(),
    );
    hsnController = TextEditingController(text: widget.product.hsnCode);

    /// Load existing image
    if (widget.product.imagePath != null &&
        widget.product.imagePath!.isNotEmpty) {
      _selectedImage = File(widget.product.imagePath!);
    }

    maxDiscountController = TextEditingController(
      text: widget.product.maxDiscount.toString(),
    );
  }

  Future<void> _pickFromGallery() async {
    final XFile? image = await _picker.pickImage(source: ImageSource.gallery);

    if (image != null) {
      setState(() {
        _selectedImage = File(image.path);
      });
    }
  }

  Future<void> _pickFromCamera() async {
    final XFile? image = await _picker.pickImage(source: ImageSource.camera);

    if (image != null) {
      setState(() {
        _selectedImage = File(image.path);
      });
    }
  }

  Future<void> _pickImage() async {
    showModalBottomSheet(
      context: context,
      builder: (context) {
        return SafeArea(
          child: Wrap(
            children: [
              ListTile(
                leading: const Icon(Icons.camera_alt),
                title: const Text("Camera"),
                onTap: () {
                  Navigator.pop(context);
                  _pickFromCamera();
                },
              ),
              ListTile(
                leading: const Icon(Icons.photo),
                title: const Text("Gallery"),
                onTap: () {
                  Navigator.pop(context);
                  _pickFromGallery();
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _updateProduct() async {
    final product = widget.product.copyWith(
      name: nameController.text,
      code: codeController.text,
      category: categoryController.text,
      subcategory: subcategoryController.text,
      brand: brandController.text,
      description: descriptionController.text,
      costPrice: double.tryParse(costPriceController.text) ?? 0,
      sellingPrice: double.tryParse(sellingController.text) ?? 0,
      quantity: int.tryParse(quantityController.text) ?? 0,
      lowStockLimit: int.tryParse(lowStockController.text) ?? 0,
      hsnCode: hsnController.text,
      imagePath: _selectedImage?.path ?? widget.product.imagePath,
      maxDiscount: double.tryParse(maxDiscountController.text) ?? 0,
    );

    try {
      await Provider.of<InventoryProvider>(
        context,
        listen: false,
      ).updateProduct(product);
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Unable to update product: $error')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("Edit Product"),
        centerTitle: true,
        flexibleSpace: AppbarWidget(),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: ListView(
          children: [
            /// 🔹 Image Section
            Center(
              child: Column(
                children: [
                  GestureDetector(
                    onTap: _pickImage,
                    child: CircleAvatar(
                      radius: 55,
                      backgroundColor: Colors.grey.shade200,
                      backgroundImage: _selectedImage != null
                          ? FileImage(_selectedImage!)
                          : null,
                      child: _selectedImage == null
                          ? const Icon(
                              Icons.camera_alt,
                              size: 40,
                              color: Colors.grey,
                            )
                          : null,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text("Tap to change product image"),
                ],
              ),
            ),

            const SizedBox(height: 20),

            TextField(
              controller: nameController,
              decoration: InputDecoration(
                labelText: "Product Name",
                enabledBorder: OutlineInputBorder(
                  borderSide: const BorderSide(color: Colors.grey, width: 1.0),
                  borderRadius: BorderRadius.circular(8.0),
                ),
              ),
            ),
            const SizedBox(height: 20),

            TextField(
              controller: codeController,
              decoration: InputDecoration(
                labelText: "Product Code",
                enabledBorder: OutlineInputBorder(
                  borderSide: const BorderSide(color: Colors.grey, width: 1.0),
                  borderRadius: BorderRadius.circular(8.0),
                ),
              ),
            ),
            const SizedBox(height: 20),

            TextField(
              controller: categoryController,
              decoration: InputDecoration(
                labelText: "Category",
                enabledBorder: OutlineInputBorder(
                  borderSide: const BorderSide(color: Colors.grey, width: 1.0),
                  borderRadius: BorderRadius.circular(8.0),
                ),
              ),
            ),
            const SizedBox(height: 20),

            TextField(
              controller: subcategoryController,
              decoration: InputDecoration(
                labelText: "Subcategory",
                enabledBorder: OutlineInputBorder(
                  borderSide: const BorderSide(color: Colors.grey, width: 1.0),
                  borderRadius: BorderRadius.circular(8.0),
                ),
              ),
            ),
            const SizedBox(height: 20),

            TextField(
              controller: brandController,
              decoration: InputDecoration(
                labelText: "Brand",
                enabledBorder: OutlineInputBorder(
                  borderSide: const BorderSide(color: Colors.grey, width: 1.0),
                  borderRadius: BorderRadius.circular(8.0),
                ),
              ),
            ),
            const SizedBox(height: 20),

            TextField(
              controller: descriptionController,
              decoration: InputDecoration(
                labelText: "Description",
                enabledBorder: OutlineInputBorder(
                  borderSide: const BorderSide(color: Colors.grey, width: 1.0),
                  borderRadius: BorderRadius.circular(8.0),
                ),
              ),
            ),
            const SizedBox(height: 20),

            TextField(
              controller: costPriceController,
              decoration: InputDecoration(
                labelText: "Cost Price",
                enabledBorder: OutlineInputBorder(
                  borderSide: const BorderSide(color: Colors.grey, width: 1.0),
                  borderRadius: BorderRadius.circular(8.0),
                ),
              ),
              keyboardType: TextInputType.number,
            ),
            const SizedBox(height: 20),

            TextField(
              controller: sellingController,
              decoration: InputDecoration(
                labelText: "Selling Price",
                enabledBorder: OutlineInputBorder(
                  borderSide: const BorderSide(color: Colors.grey, width: 1.0),
                  borderRadius: BorderRadius.circular(8.0),
                ),
              ),
              keyboardType: TextInputType.number,
            ),
            const SizedBox(height: 20),

            TextField(
              controller: quantityController,
              decoration: InputDecoration(
                labelText: "Quantity",
                enabledBorder: OutlineInputBorder(
                  borderSide: const BorderSide(color: Colors.grey, width: 1.0),
                  borderRadius: BorderRadius.circular(8.0),
                ),
              ),
              keyboardType: TextInputType.number,
            ),
            const SizedBox(height: 20),

            TextField(
              controller: lowStockController,
              decoration: InputDecoration(
                labelText: "Low Stock Limit",
                enabledBorder: OutlineInputBorder(
                  borderSide: const BorderSide(color: Colors.grey, width: 1.0),
                  borderRadius: BorderRadius.circular(8.0),
                ),
              ),
              keyboardType: TextInputType.number,
            ),
            const SizedBox(height: 20),

            TextField(
              controller: hsnController,
              decoration: InputDecoration(
                labelText: "HSN Code",
                enabledBorder: OutlineInputBorder(
                  borderSide: const BorderSide(color: Colors.grey, width: 1.0),
                  borderRadius: BorderRadius.circular(8.0),
                ),
              ),
            ),
            const SizedBox(height: 20),

            TextField(
              controller: maxDiscountController,
              decoration: InputDecoration(
                labelText: "Maximum Discount",
                enabledBorder: OutlineInputBorder(
                  borderSide: const BorderSide(color: Colors.grey, width: 1.0),
                  borderRadius: BorderRadius.circular(8.0),
                ),
              ),
            ),
            const SizedBox(height: 20),
            ElevatedButton(
              onPressed: _updateProduct,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.brand500,
                foregroundColor: Colors.white,
              ),
              child: const Text("Update Product"),
            ),
          ],
        ),
      ),
    );
  }
}
