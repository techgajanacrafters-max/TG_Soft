import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the logo used by bill PDFs is bundled', () async {
    final logoData = await rootBundle.load('assets/logo/tg logo.jpeg');

    expect(logoData.lengthInBytes, greaterThan(0));
  });
}
