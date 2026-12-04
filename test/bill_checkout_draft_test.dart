import 'package:flutter_test/flutter_test.dart';
import 'package:tgsoft/models/bill_checkout_draft.dart';
import 'package:tgsoft/models/bill_type.dart';
import 'package:tgsoft/models/purchase_item.dart';

void main() {
  group('BillCheckoutDraftCollection', () {
    test(
      'pending bills exclude saved invoices without implying WhatsApp sent',
      () {
        final saved = BillCheckoutDraft(billType: BillType.b2c)
          ..customerName = 'Customer A'
          ..isSaved = true;
        final second = BillCheckoutDraft(billType: BillType.b2c)
          ..customerName = 'Customer B';
        final third = BillCheckoutDraft(billType: BillType.b2c)
          ..customerName = 'Customer C';
        final bills = BillCheckoutDraftCollection()
          ..add(saved)
          ..add(second)
          ..add(third);

        expect(bills.pendingBills, [second, third]);
        expect(saved.whatsAppLaunched, isFalse);

        saved.whatsAppLaunched = true;
        expect(saved.isSaved, isTrue);
        expect(saved.whatsAppLaunched, isTrue);
        second.isSaved = true;
        expect(bills.pendingBills, [third]);
        third.isSaved = true;
        expect(bills.pendingBills, isEmpty);
      },
    );

    test('adds and switches between independent customer bills', () {
      final first =
          BillCheckoutDraft(
              billType: BillType.b2c,
              cartItems: [
                PurchaseItem(
                  productId: 'product-a',
                  quantity: 2,
                  unitPrice: 10,
                  total: 20,
                ),
              ],
            )
            ..customerName = 'Customer A'
            ..phone = '916380401950'
            ..discount = '5';
      final second = first.copy()
        ..customerName = 'Customer B'
        ..phone = '919876543210'
        ..discount = '0';

      final bills = BillCheckoutDraftCollection()
        ..add(first)
        ..add(second);
      bills.select(1);
      bills[1].cartItems[0].quantity = 4;
      bills[1].cartItems[0].total = 40;

      expect(bills.activeIndex, 1);
      expect(bills[0].customerName, 'Customer A');
      expect(bills[0].phone, '916380401950');
      expect(bills[0].discount, '5');
      expect(bills[0].cartItems.single.quantity, 2);
      expect(bills[1].customerName, 'Customer B');
      expect(bills[1].cartItems.single.quantity, 4);
    });

    test('removing a bill keeps the selected remaining bill and its data', () {
      final first = BillCheckoutDraft(billType: BillType.b2c)
        ..customerName = 'Customer A';
      final second = BillCheckoutDraft(billType: BillType.b2b)
        ..customerName = 'Customer B'
        ..selectedDealerId = 'dealer-b';
      final third = BillCheckoutDraft(billType: BillType.b2c)
        ..customerName = 'Customer C';
      final bills = BillCheckoutDraftCollection()
        ..add(first)
        ..add(second)
        ..add(third)
        ..select(2);

      final removed = bills.removeAt(1);

      expect(removed.customerName, 'Customer B');
      expect(bills.activeIndex, 1);
      expect(bills.length, 2);
      expect(bills[bills.activeIndex].customerName, 'Customer C');
      expect(bills[0].customerName, 'Customer A');
    });

    test(
      'removing one pending bill preserves other drafts and saved invoice',
      () {
        final saved = BillCheckoutDraft(billType: BillType.b2c)
          ..customerName = 'Saved Customer'
          ..isSaved = true;
        final first = BillCheckoutDraft(billType: BillType.b2c)
          ..customerName = 'Customer A';
        final second = BillCheckoutDraft(billType: BillType.b2c)
          ..customerName = 'Customer B';
        final bills = BillCheckoutDraftCollection()
          ..add(saved)
          ..add(first)
          ..add(second);

        expect(bills.removeAt(bills.indexOf(first)), same(first));

        expect(bills.pendingBills, [second]);
        expect(bills, contains(saved));
        expect(saved.isSaved, isTrue);

        expect(bills.removeAt(bills.indexOf(second)), same(second));
        expect(bills.pendingBills, isEmpty);
        expect(bills, [saved]);
      },
    );
  });
}
