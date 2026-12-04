import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'admin_pin_crypto.dart';

class AdminPinService {
  static const String defaultPin = '1234';

  FirebaseFirestore get _firestore => FirebaseFirestore.instance;

  static Future<Map<String, dynamic>> createDefaultPinRecord() async => {
    ...await AdminPinCrypto.createRecord(defaultPin),
    'updatedAt': FieldValue.serverTimestamp(),
  };

  DocumentReference<Map<String, dynamic>> _pinReference(String uid) =>
      _firestore.collection('admin_pin_secrets').doc(uid);

  Future<void> initializeDefaultPinIfMissing() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw StateError('The owner session has expired. Please sign in again.');
    }

    final reference = _pinReference(user.uid);
    final existing = await reference.get(
      const GetOptions(source: Source.server),
    );
    if (existing.exists) return;

    final defaultRecord = await createDefaultPinRecord();
    await _firestore.runTransaction<void>((transaction) async {
      final snapshot = await transaction.get(reference);
      if (snapshot.exists) return;
      transaction.set(reference, defaultRecord);
    });
  }

  Future<bool> verifyPin(String pin) async {
    if (!AdminPinCrypto.isValidPin(pin)) return false;

    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw StateError('The owner session has expired. Please sign in again.');
    }

    final reference = _pinReference(user.uid);
    final snapshot = await reference.get(
      const GetOptions(source: Source.server),
    );
    Map<String, dynamic> pinRecord;
    if (snapshot.exists) {
      pinRecord = snapshot.data()!;
    } else {
      await initializeDefaultPinIfMissing();
      final initializedSnapshot = await reference.get(
        const GetOptions(source: Source.server),
      );
      final initializedRecord = initializedSnapshot.data();
      if (initializedRecord == null) {
        throw StateError('The default Admin PIN could not be initialized.');
      }
      pinRecord = initializedRecord;
    }

    if (pinRecord['version'] == 1) {
      throw const AdminPinMigrationRequiredException();
    }
    return AdminPinCrypto.verifyPin(pin, pinRecord);
  }

  Future<void> setPin(String pin) async {
    if (!AdminPinCrypto.isValidPin(pin)) {
      throw ArgumentError('PIN must be exactly four digits.');
    }

    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw StateError('The owner session has expired. Please sign in again.');
    }

    final pinRecord = await AdminPinCrypto.createRecord(pin);
    await user.getIdToken(true);
    await _pinReference(
      user.uid,
    ).set({...pinRecord, 'updatedAt': FieldValue.serverTimestamp()});
  }
}

class AdminPinMigrationRequiredException implements Exception {
  const AdminPinMigrationRequiredException();

  @override
  String toString() =>
      'This Admin PIN uses the previous format. Reset it with your account password to migrate it.';
}
