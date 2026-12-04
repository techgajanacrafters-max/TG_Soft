import 'package:flutter_test/flutter_test.dart';
import 'package:tgsoft/themeData/colors.dart';

void main() {
  test('brand palette matches the specified shades', () {
    expect(
      [
        AppColors.brand50,
        AppColors.brand100,
        AppColors.brand200,
        AppColors.brand300,
        AppColors.brand400,
        AppColors.brand500,
        AppColors.brand600,
        AppColors.brand700,
        AppColors.brand800,
        AppColors.brand900,
      ].map((color) => color.toARGB32()).toList(),
      [
        0xFFC8FDFF,
        0xFFA8F3FF,
        0xFF92E0ED,
        0xFF78C9D7,
        0xFF5DB4C1,
        0xFF409DAB,
        0xFF247F8C,
        0xFF036773,
        0xFF004F59,
        0xFF00353C,
      ],
    );
  });

  test('application theme keeps the specified primary color', () {
    expect(AppColors.primary.toARGB32(), 0xFF409DAB);
    expect(AppTheme.light.colorScheme.primary, AppColors.brand500);
  });
}
