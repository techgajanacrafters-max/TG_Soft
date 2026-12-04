import 'package:flutter_test/flutter_test.dart';
import 'package:tgsoft/services/admin_pin_crypto.dart';

void main() {
  test('matches a PBKDF2-HMAC-SHA256 reference vector', () async {
    expect(
      await AdminPinCrypto.verifyPin('0042', {
        'version': 2,
        'algorithm': 'pbkdf2_hmac_sha256',
        'iterations': 120000,
        'salt': '00112233445566778899aabbccddeeff',
        'hash':
            'd55e63ffb039d92779881196993751713cbaedcfe6edc09c370f6d2ab292ff7b',
      }),
      isTrue,
    );
  });

  test('hashes PINs with unique salts and preserves leading zeros', () async {
    final firstRecord = await AdminPinCrypto.createRecord('0042');
    final secondRecord = await AdminPinCrypto.createRecord('0042');

    expect(firstRecord['salt'], isNot(secondRecord['salt']));
    expect(firstRecord['hash'], isNot(secondRecord['hash']));
    expect(firstRecord.containsKey('pin'), isFalse);
    expect(await AdminPinCrypto.verifyPin('0042', firstRecord), isTrue);
    expect(await AdminPinCrypto.verifyPin('42', firstRecord), isFalse);
    expect(await AdminPinCrypto.verifyPin('9999', firstRecord), isFalse);
  });

  test('only the newest hashed PIN matches', () async {
    final firstRecord = await AdminPinCrypto.createRecord('5678');
    final latestRecord = await AdminPinCrypto.createRecord('9999');

    expect(await AdminPinCrypto.verifyPin('5678', firstRecord), isTrue);
    expect(await AdminPinCrypto.verifyPin('5678', latestRecord), isFalse);
    expect(await AdminPinCrypto.verifyPin('9999', latestRecord), isTrue);
  });

  test('rejects malformed records and invalid PIN shapes', () async {
    final record = await AdminPinCrypto.createRecord('1234');
    expect(await AdminPinCrypto.verifyPin('123', record), isFalse);
    expect(
      await AdminPinCrypto.verifyPin('1234', {...record, 'version': 1}),
      isFalse,
    );
    expect(
      await AdminPinCrypto.verifyPin('1234', {...record, 'hash': 'not-a-hash'}),
      isFalse,
    );
  });
}
