import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tgsoft/screens/inventory_login_screen.dart';
import 'package:tgsoft/screens/profile_page.dart';
import 'package:tgsoft/services/pin_service.dart';
import 'package:tgsoft/widgets/global_loading_animation.dart';

void main() {
  group('Inventory default PIN', () {
    test('is fixed at 0000 for every inventory authentication', () async {
      final pinService = PinService();

      expect(await pinService.getPin(UserRole.inventory), '0000');
      await pinService.savePin('0000', UserRole.inventory);
      expect(await pinService.getPin(UserRole.inventory), '0000');
      await pinService.clearPin(UserRole.inventory);
      expect(await pinService.getPin(UserRole.inventory), '0000');
      await expectLater(
        pinService.savePin('1234', UserRole.inventory),
        throwsArgumentError,
      );
    });

    testWidgets('rejects incorrect PIN and accepts 0000 in the login flow', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: const InventoryLoginScreen(),
          onGenerateRoute: (settings) => MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => const Scaffold(body: Text('Inventory opened')),
          ),
        ),
      );

      for (var i = 0; i < 4; i++) {
        await tester.tap(find.text('1'));
      }
      await tester.pumpAndSettle();
      expect(find.text('Incorrect PIN. Try again!'), findsOneWidget);
      expect(find.text('Inventory opened'), findsNothing);

      for (var i = 0; i < 4; i++) {
        await tester.tap(find.text('0'));
      }
      await tester.pumpAndSettle();
      expect(find.text('Inventory opened'), findsOneWidget);
    });
  });

  group('Admin PIN reset dialog lifecycle', () {
    testWidgets('can repeatedly cancel and back out without lifecycle errors', (
      tester,
    ) async {
      await _pumpDialogHost(tester, onReset: (_, _) async {});

      for (var attempt = 0; attempt < 3; attempt++) {
        await tester.tap(find.text('Open reset'));
        await tester.pumpAndSettle();
        expect(find.text('Reset Admin PIN'), findsOneWidget);

        if (attempt == 1) {
          await tester.binding.handlePopRoute();
        } else {
          await tester.tap(find.text('Cancel'));
        }
        await tester.pumpAndSettle();
        expect(find.text('Reset Admin PIN'), findsNothing);
      }
    });

    testWidgets('save blocks back navigation until completion', (tester) async {
      final resetCompleter = Completer<void>();
      String? savedPassword;
      String? savedPin;

      await _pumpDialogHost(
        tester,
        onReset: (password, pin) async {
          savedPassword = password;
          savedPin = pin;
          await resetCompleter.future;
        },
      );

      await tester.tap(find.text('Open reset'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(0), 'account-password');
      await tester.enterText(find.byType(TextField).at(1), '0000');
      await tester.enterText(find.byType(TextField).at(2), '0000');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      await tester.tap(find.text('Reset PIN'));
      await tester.pump();

      expect(find.byType(GlobalLoadingAnimation), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.text('Reset Admin PIN'), findsOneWidget);

      resetCompleter.complete();
      await tester.pumpAndSettle();
      expect(find.text('Reset Admin PIN'), findsNothing);
      expect(savedPassword, 'account-password');
      expect(savedPin, '0000');
    });

    testWidgets('failed save reports an error and remains cancellable', (
      tester,
    ) async {
      await _pumpDialogHost(
        tester,
        onReset: (_, _) async => throw StateError('reset failed'),
      );

      await tester.tap(find.text('Open reset'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(0), 'account-password');
      await tester.enterText(find.byType(TextField).at(1), '1234');
      await tester.enterText(find.byType(TextField).at(2), '1234');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      await tester.tap(find.text('Reset PIN'));
      await tester.pumpAndSettle();

      expect(find.textContaining('reset failed'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Reset Admin PIN'), findsNothing);
    });
  });
}

Future<void> _pumpDialogHost(
  WidgetTester tester, {
  required Future<void> Function(String password, String pin) onReset,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: ElevatedButton(
              onPressed: () => showDialog<bool>(
                context: context,
                builder: (_) => AdminPinResetDialog(
                  ownerEmail: 'owner@example.com',
                  onReset: onReset,
                ),
              ),
              child: const Text('Open reset'),
            ),
          ),
        ),
      ),
    ),
  );
}
