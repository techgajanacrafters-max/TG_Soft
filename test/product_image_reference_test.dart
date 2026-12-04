import 'package:flutter_test/flutter_test.dart';
import 'package:tgsoft/services/product_image_reference.dart';
import 'package:tgsoft/widgets/product_image.dart';
import 'package:flutter/material.dart';

void main() {
  test('local paths and Firebase Storage references are not persisted', () {
    expect(ProductImageReference.persistedReference(null), isNull);
    expect(ProductImageReference.persistedReference(''), isNull);
    expect(
      ProductImageReference.persistedReference(r'C:\Users\Owner\image.png'),
      isNull,
    );
    expect(
      ProductImageReference.persistedReference('gs://bucket/product.png'),
      isNull,
    );
  });

  test('only absolute HTTP image references are retained', () {
    expect(
      ProductImageReference.persistedReference(
        'https://cdn.example.test/item.png',
      ),
      'https://cdn.example.test/item.png',
    );
    expect(
      ProductImageReference.persistedReference('https:///missing-host'),
      isNull,
    );
  });

  testWidgets('missing product images use the TGSoft logo asset', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: ProductImage(imagePath: null)),
    );
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Image &&
            widget.image is AssetImage &&
            (widget.image as AssetImage).assetName ==
                'assets/logo/tg logo.jpeg',
      ),
      findsOneWidget,
    );
  });

  testWidgets('unavailable local product images fall back to the TGSoft logo', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: ProductImage(imagePath: '/missing/tgsoft-product-image.png'),
      ),
    );
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    });
    await tester.pump();
    await tester.pumpAndSettle();
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Image &&
            widget.image is AssetImage &&
            (widget.image as AssetImage).assetName ==
                'assets/logo/tg logo.jpeg',
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
