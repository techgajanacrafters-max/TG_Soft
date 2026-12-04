import 'package:flutter/material.dart';

/// A subtle, non-intrusive TGSoft logo watermark for Flutter application screens.
/// Uses [IgnorePointer] to ensure zero interference with touches, scrolling, and user input.
class TgSoftWatermark extends StatelessWidget {
  final double size;
  final double opacity;
  final Alignment alignment;

  const TgSoftWatermark({
    super.key,
    this.size = 280,
    this.opacity = 0.04,
    this.alignment = Alignment.center,
  });

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: IgnorePointer(
        child: Align(
          alignment: alignment,
          child: Opacity(
            opacity: opacity,
            child: Image.asset(
              'assets/logo/tg logo.jpeg',
              width: size,
              height: size,
              fit: BoxFit.contain,
            ),
          ),
        ),
      ),
    );
  }
}
