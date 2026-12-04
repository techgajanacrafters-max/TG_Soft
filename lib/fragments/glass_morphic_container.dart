import 'package:flutter/material.dart';
import 'package:tgsoft/themeData/colors.dart';

class GlassmorphicContainer extends StatelessWidget {
  final Widget child;
  final double? width;
  final double? height;
  final Color color;
  final Color bordercolor;

  const GlassmorphicContainer({
    super.key,
    required this.child,
    this.width,
    this.height,
    required this.color,
    required this.bordercolor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(80),
      ),
      child: InkWell(
        splashColor: Colors.grey,
        highlightColor: AppColors.brand600,
        child: Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(80),
            border: Border.all(width: 2.0, color: bordercolor),
            color: Colors.transparent,
          ),
          child: child,
        ),
      ),
    );
  }
}
