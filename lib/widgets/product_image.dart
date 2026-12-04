import 'dart:io';

import 'package:flutter/material.dart';

class ProductImage extends StatelessWidget {
  final String? imagePath;
  final double? width;
  final double? height;
  final BoxFit fit;

  const ProductImage({
    super.key,
    required this.imagePath,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
  });

  Widget _logo() => Image.asset(
    'assets/logo/tg logo.jpeg',
    width: width,
    height: height,
    fit: BoxFit.contain,
    errorBuilder: (_, _, _) => Icon(
      Icons.broken_image_outlined,
      color: Colors.grey.shade500,
      size: 40,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final path = imagePath?.trim();
    if (path == null || path.isEmpty) return _logo();

    final uri = Uri.tryParse(path);
    if (uri != null && (uri.scheme == 'http' || uri.scheme == 'https')) {
      return Image.network(
        path,
        width: width,
        height: height,
        fit: fit,
        errorBuilder: (_, _, _) => _logo(),
      );
    }

    final file = uri?.scheme == 'file' ? File.fromUri(uri!) : File(path);
    return Image.file(
      file,
      width: width,
      height: height,
      fit: fit,
      errorBuilder: (_, _, _) => _logo(),
    );
  }
}
