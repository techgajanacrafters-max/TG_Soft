// From Uiverse.io by Vazafirst - https://uiverse.io/Vazafirst/tame-snail-33
// MIT License, Copyright (c) dimasptrautmaa, dimasptrautmaa (dimas putra), Vazafirst (Vazafirst)
import 'dart:math' as math;

import 'package:flutter/material.dart';

class GlobalLoadingAnimation extends StatefulWidget {
  const GlobalLoadingAnimation({
    super.key,
    this.size = 190,
    Color? color,
    double? strokeWidth,
  });

  final double size;

  @override
  State<GlobalLoadingAnimation> createState() => _GlobalLoadingAnimationState();
}

class _GlobalLoadingAnimationState extends State<GlobalLoadingAnimation>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'loading',
      liveRegion: true,
      child: SizedBox.square(
        dimension: widget.size,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) => CustomPaint(
            painter: _LoadingRingsPainter(_controller.value),
            child: widget.size >= 64
                ? const Center(
                    child: Text(
                      'loading',
                      style: TextStyle(
                        color: Color(0xFF334155),
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.6,
                      ),
                    ),
                  )
                : null,
          ),
        ),
      ),
    );
  }
}

class _LoadingRingsPainter extends CustomPainter {
  const _LoadingRingsPainter(this.progress);

  final double progress;

  static const _colors = <Color>[
    Color.fromRGBO(240, 42, 230, 1),
    Color.fromRGBO(240, 19, 67, 1),
    Color.fromRGBO(3, 170, 170, 1),
    Color.fromRGBO(207, 135, 1, 1),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final baseRadius = math.min(size.width, size.height) / 2;
    const insets = <double>[0, 0.08, 0.16, 0.24];
    const axes = <double>[0.0, 0.72, 1.43, 2.18];

    for (var index = 0; index < _colors.length; index++) {
      final angle = (progress * 2 * math.pi) + axes[index];
      final radius = baseRadius * (1 - insets[index]) - 1;
      final perspective = 0.22 + 0.78 * math.cos(angle).abs();
      final paint = Paint()
        ..color = _colors[index]
        ..style = PaintingStyle.stroke
        ..strokeWidth = size.shortestSide < 40 ? 1.2 : 2.0
        ..isAntiAlias = true;

      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(angle);
      canvas.scale(1, perspective);
      canvas.drawCircle(Offset.zero, radius, paint);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _LoadingRingsPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
