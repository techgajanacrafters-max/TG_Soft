import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

class AdminPinCrypto {
  static const int iterations = 120000;
  static const String algorithm = 'pbkdf2_hmac_sha256';
  static const int version = 2;

  static Future<Map<String, dynamic>> createRecord(String pin) async {
    if (!isValidPin(pin)) {
      throw ArgumentError('PIN must be exactly four digits.');
    }

    final random = Random.secure();
    final salt = List<int>.generate(16, (_) => random.nextInt(256));
    final saltHex = _encodeHex(salt);
    final hash = await compute(_deriveHash, {
      'pin': pin,
      'salt': saltHex,
      'iterations': iterations,
    });

    return {
      'version': version,
      'algorithm': algorithm,
      'iterations': iterations,
      'salt': saltHex,
      'hash': hash,
    };
  }

  static Future<bool> verifyPin(String pin, Map<String, dynamic> record) async {
    if (!isValidPin(pin) ||
        record['version'] != version ||
        record['algorithm'] != algorithm ||
        record['iterations'] != iterations) {
      return false;
    }

    final salt = record['salt'];
    final expectedHash = record['hash'];
    if (salt is! String ||
        !RegExp(r'^[0-9a-f]{32}$').hasMatch(salt) ||
        expectedHash is! String ||
        !RegExp(r'^[0-9a-f]{64}$').hasMatch(expectedHash)) {
      return false;
    }

    final actualHash = await compute(_deriveHash, {
      'pin': pin,
      'salt': salt,
      'iterations': iterations,
    });
    return _constantTimeEquals(actualHash, expectedHash);
  }

  static bool isValidPin(String pin) => RegExp(r'^\d{4}$').hasMatch(pin);

  static String _deriveHash(Map<String, Object> arguments) {
    final pin = arguments['pin']! as String;
    final salt = _decodeHex(arguments['salt']! as String);
    final iterationCount = arguments['iterations']! as int;
    final hmac = Hmac(sha256, utf8.encode(pin));
    var u = hmac.convert([...salt, 0, 0, 0, 1]).bytes;
    final derivedKey = List<int>.from(u);

    for (var iteration = 1; iteration < iterationCount; iteration++) {
      u = hmac.convert(u).bytes;
      for (var index = 0; index < derivedKey.length; index++) {
        derivedKey[index] ^= u[index];
      }
    }
    return _encodeHex(derivedKey);
  }

  static List<int> _decodeHex(String value) => [
    for (var index = 0; index < value.length; index += 2)
      int.parse(value.substring(index, index + 2), radix: 16),
  ];

  static String _encodeHex(List<int> bytes) =>
      bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();

  static bool _constantTimeEquals(String first, String second) {
    var difference = first.length ^ second.length;
    for (var index = 0; index < first.length; index++) {
      difference |= first.codeUnitAt(index) ^ second.codeUnitAt(index);
    }
    return difference == 0;
  }
}
