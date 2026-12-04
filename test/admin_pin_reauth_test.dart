import 'package:flutter_test/flutter_test.dart';
import 'package:tgsoft/services/admin_pin_crypto.dart';

void main() {
  group('Admin PIN validation and error prevention', () {
    test('4-digit PIN is strictly numeric 4 digits', () {
      expect(AdminPinCrypto.isValidPin('0000'), isTrue);
      expect(AdminPinCrypto.isValidPin('1234'), isTrue);
      expect(AdminPinCrypto.isValidPin('9999'), isTrue);
      expect(AdminPinCrypto.isValidPin('123'), isFalse);
      expect(AdminPinCrypto.isValidPin('12345'), isFalse);
      expect(AdminPinCrypto.isValidPin('abcd'), isFalse);
      expect(AdminPinCrypto.isValidPin(''), isFalse);
    });

    test('reauth distinguishes Admin PIN (4 digits) from account password (6+ chars)', () {
      // 1234 is the default Admin PIN, but cannot be a valid Firebase password
      // because Firebase Auth enforces >= 6 chars.
      final enteredPin = '1234';
      final isPin = RegExp(r'^\d{4}$').hasMatch(enteredPin);
      expect(isPin, isTrue);

      final enteredPassword = 'mySecurePassword123';
      final isPasswordPin = RegExp(r'^\d{4}$').hasMatch(enteredPassword);
      expect(isPasswordPin, isFalse);
      expect(enteredPassword.length >= 6, isTrue);
    });

    test('new PIN 0000 creates a verifiable record', () async {
      final record = await AdminPinCrypto.createRecord('0000');
      expect(record['version'], equals(2));
      expect(record['algorithm'], equals('pbkdf2_hmac_sha256'));
      expect(record['iterations'], equals(120000));
      expect(await AdminPinCrypto.verifyPin('0000', record), isTrue);
      expect(await AdminPinCrypto.verifyPin('1234', record), isFalse);
    });
  });
}
