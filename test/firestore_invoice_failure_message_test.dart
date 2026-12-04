import 'package:flutter_test/flutter_test.dart';
import 'package:tgsoft/services/firestore_invoice_transactions.dart';

void main() {
  const reference = 'inv-diagnostic-1';

  test(
    'classifies Firestore permission denial without implying network failure',
    () {
      expect(
        invoiceSaveFailureMessage('permission-denied', reference),
        contains('Access denied'),
      );
      expect(
        invoiceSaveFailureMessage('permission-denied', reference),
        contains(reference),
      );
    },
  );

  test('classifies authentication and network failures separately', () {
    expect(
      invoiceSaveFailureMessage('unauthenticated', reference),
      contains('session has expired'),
    );
    expect(
      invoiceSaveFailureMessage('unavailable', reference),
      contains('No internet connection'),
    );
  });

  test('classifies missing data and unknown database failures safely', () {
    expect(
      invoiceSaveFailureMessage('not-found', reference),
      contains('Required account or business information is missing'),
    );
    expect(
      invoiceSaveFailureMessage('internal', reference),
      contains('Unable to save the bill'),
    );
  });
}
