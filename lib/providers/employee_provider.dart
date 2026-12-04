import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../models/employee.dart';
import '../services/plan_limit_guard.dart';

class EmployeeProvider extends ChangeNotifier {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _subscription;
  final Map<String, StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>>
  _attendanceSubscriptions = {};
  List<Employee> _employees = [];
  Set<String> _activeAttendanceEmployeeIds = {};
  String? _shopId;
  String? _adminId;
  bool _isLoading = false;
  String? _errorMessage;

  List<Employee> get employees => List.unmodifiable(_employees);
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  bool isEmployeeActive(String employeeId) =>
      _activeAttendanceEmployeeIds.contains(employeeId);

  void setScope(String? shopId, String? adminId, {bool force = false}) {
    final trimmedShopId = shopId?.trim();
    final trimmedAdminId = adminId?.trim();
    final nextShopId = trimmedShopId == null || trimmedShopId.isEmpty
        ? null
        : trimmedShopId;
    final nextAdminId = trimmedAdminId == null || trimmedAdminId.isEmpty
        ? null
        : trimmedAdminId;
    if (!force && _shopId == nextShopId && _adminId == nextAdminId) return;

    unawaited(_subscription?.cancel());
    for (final subscription in _attendanceSubscriptions.values) {
      unawaited(subscription.cancel());
    }
    _subscription = null;
    _attendanceSubscriptions.clear();
    _shopId = nextShopId;
    _adminId = nextAdminId;
    _employees = [];
    _activeAttendanceEmployeeIds = {};
    _errorMessage = null;

    if (_shopId == null || _adminId == null) {
      _isLoading = false;
      notifyListeners();
      return;
    }

    _isLoading = true;
    notifyListeners();
    _subscribe();
  }

  void _subscribe() {
    final shopId = _shopId;
    final adminId = _adminId;
    if (shopId == null || adminId == null) return;

    _subscription = _firestore
        .collection('employees')
        .where('shopId', isEqualTo: shopId)
        .where('adminId', isEqualTo: adminId)
        .snapshots()
        .listen(
          (snapshot) {
            if (_shopId != shopId || _adminId != adminId) return;
            _employees =
                snapshot.docs
                    .map((doc) => Employee.fromJson(doc.data(), doc.id))
                    .toList()
                  ..sort(
                    (a, b) =>
                        a.name.toLowerCase().compareTo(b.name.toLowerCase()),
                  );
            _syncAttendanceSubscriptions(
              _employees.map((employee) => employee.id),
              shopId,
              adminId,
            );
            _isLoading = false;
            _errorMessage = null;
            notifyListeners();
          },
          onError: (Object error, StackTrace stackTrace) {
            if (_shopId != shopId || _adminId != adminId) return;
            debugPrint('Unable to load employees: $error');
            _isLoading = false;
            _errorMessage = 'Unable to load employees. Please try again.';
            notifyListeners();
          },
        );
  }

  void _syncAttendanceSubscriptions(
    Iterable<String> employeeIds,
    String shopId,
    String adminId,
  ) {
    final employeeIdSet = employeeIds.toSet();
    final removedIds = _attendanceSubscriptions.keys
        .where((employeeId) => !employeeIdSet.contains(employeeId))
        .toList();
    for (final employeeId in removedIds) {
      unawaited(_attendanceSubscriptions.remove(employeeId)!.cancel());
      _activeAttendanceEmployeeIds.remove(employeeId);
    }
    for (final employeeId in employeeIdSet) {
      if (_attendanceSubscriptions.containsKey(employeeId)) continue;
      _attendanceSubscriptions[employeeId] = _firestore
          .collection('attendance_active')
          .doc(employeeId)
          .snapshots()
          .listen(
            (snapshot) {
              if (_shopId != shopId || _adminId != adminId) return;
              final data = snapshot.data();
              if (snapshot.exists &&
                  data?['employeeId'] == employeeId &&
                  data?['shopId'] == shopId &&
                  data?['adminId'] == adminId) {
                _activeAttendanceEmployeeIds.add(employeeId);
              } else {
                _activeAttendanceEmployeeIds.remove(employeeId);
              }
              notifyListeners();
            },
            onError: (Object error, StackTrace stackTrace) {
              if (_shopId != shopId || _adminId != adminId) return;
              debugPrint('Unable to load employee attendance status: $error');
            },
          );
    }
  }

  void retry() {
    setScope(_shopId, _adminId, force: true);
  }

  Future<void> createEmployee({
    required String name,
    required String phone,
    required String email,
    required String designation,
    required String address,
    required String attendancePin,
  }) async {
    final shopId = _shopId;
    final adminId = _adminId;
    final normalizedName = name.trim();
    final normalizedPin = attendancePin.trim();
    if (shopId == null || adminId == null) {
      throw StateError('No assigned shop is available for this account.');
    }
    if (normalizedName.isEmpty) {
      throw ArgumentError('Employee name is required.');
    }
    if (!RegExp(r'^\d{3}$').hasMatch(normalizedPin)) {
      throw ArgumentError('Employee attendance PIN must be exactly 3 digits.');
    }

    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || uid != adminId) {
      throw StateError(
        'The signed-in owner does not match the employee scope.',
      );
    }
    final normalizedPhone = phone.replaceAll(RegExp(r'\D'), '');
    if (phone.trim().isNotEmpty &&
        (normalizedPhone.length < 7 || normalizedPhone.length > 15)) {
      throw ArgumentError('Enter a valid phone number.');
    }
    if (email.trim().isNotEmpty && !email.contains('@')) {
      throw ArgumentError('Enter a valid email address.');
    }

    final employeeReference = _firestore.collection('employees').doc();
    final counterReference = _firestore
        .collection('shops')
        .doc(shopId)
        .collection('usage_counters')
        .doc('employees');
    final pinReference = _firestore
        .collection('shops')
        .doc(shopId)
        .collection('employee_identity_keys')
        .doc('pin-$normalizedPin');
    final phoneReference = normalizedPhone.isEmpty
        ? null
        : _firestore
              .collection('shops')
              .doc(shopId)
              .collection('employee_identity_keys')
              .doc('phone-$normalizedPhone');

    await _firestore.runTransaction((transaction) async {
      final counterSnapshot = await transaction.get(counterReference);
      final pinSnapshot = await transaction.get(pinReference);
      final phoneSnapshot = phoneReference == null
          ? null
          : await transaction.get(phoneReference);
      final counter = counterSnapshot.data();
      if (!counterSnapshot.exists ||
          counter == null ||
          counter['shopId'] != shopId ||
          counter['schemaVersion'] != 1 ||
          counter['employeeCount'] is! int ||
          (counter['employeeCount'] as int) < 0) {
        throw StateError('Employee usage metadata is missing or invalid.');
      }
      if (pinSnapshot.exists || phoneSnapshot?.exists == true) {
        throw StateError('The attendance PIN or phone number is already used.');
      }

      await PlanLimitGuard.enforceCreationLimit(
        transaction: transaction,
        firestore: _firestore,
        ownerUid: uid,
        shopId: shopId,
        resource: 'employees',
        currentCount: counter['employeeCount'] as int,
      );
      final employeeId = employeeReference.id;
      transaction.set(employeeReference, {
        'name': normalizedName,
        'phone': phone.trim(),
        'email': email.trim(),
        'designation': designation.trim(),
        'address': address.trim(),
        'attendancePin': normalizedPin,
        'shopId': shopId,
        'adminId': adminId,
        'createdAt': DateTime.now().toIso8601String(),
        'phoneNormalized': normalizedPhone,
      });
      transaction.set(pinReference, {
        'shopId': shopId,
        'ownerUid': uid,
        'employeeId': employeeId,
        'kind': 'pin',
        'value': normalizedPin,
      });
      if (phoneReference != null) {
        transaction.set(phoneReference, {
          'shopId': shopId,
          'ownerUid': uid,
          'employeeId': employeeId,
          'kind': 'phone',
          'value': normalizedPhone,
        });
      }
      transaction.update(counterReference, {
        'employeeCount': (counter['employeeCount'] as int) + 1,
        'lastMutation': 'employee_create',
        'lastMutationId': employeeId,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  Future<void> deleteEmployee(String employeeId) async {
    final shopId = _shopId;
    final adminId = _adminId;
    if (shopId == null || adminId == null) {
      throw StateError('No assigned business is available.');
    }

    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || uid != adminId) {
      throw StateError(
        'The signed-in owner does not match the employee scope.',
      );
    }

    final employeeReference = _firestore
        .collection('employees')
        .doc(employeeId);
    final counterReference = _firestore
        .collection('shops')
        .doc(shopId)
        .collection('usage_counters')
        .doc('employees');

    await _firestore.runTransaction((transaction) async {
      final employeeSnapshot = await transaction.get(employeeReference);
      final counterSnapshot = await transaction.get(counterReference);
      final employee = employeeSnapshot.data();
      final counter = counterSnapshot.data();
      if (!employeeSnapshot.exists ||
          employee == null ||
          employee['shopId'] != shopId ||
          employee['adminId'] != adminId) {
        throw StateError('Employee does not belong to the assigned business.');
      }
      if (!counterSnapshot.exists ||
          counter == null ||
          counter['shopId'] != shopId ||
          counter['schemaVersion'] != 1 ||
          counter['employeeCount'] is! int ||
          (counter['employeeCount'] as int) < 1) {
        throw StateError('Employee usage metadata is missing or invalid.');
      }

      final pin = employee['attendancePin'] as String? ?? '';
      final phone = employee['phoneNormalized'] as String? ?? '';
      final pinReference = _firestore
          .collection('shops')
          .doc(shopId)
          .collection('employee_identity_keys')
          .doc('pin-$pin');
      final phoneReference = phone.isEmpty
          ? null
          : _firestore
                .collection('shops')
                .doc(shopId)
                .collection('employee_identity_keys')
                .doc('phone-$phone');
      final pinSnapshot = await transaction.get(pinReference);
      final phoneSnapshot = phoneReference == null
          ? null
          : await transaction.get(phoneReference);
      if ((pinSnapshot.exists &&
              pinSnapshot.data()?['employeeId'] != employeeId) ||
          (phoneSnapshot?.exists == true &&
              phoneSnapshot?.data()?['employeeId'] != employeeId)) {
        throw StateError('Employee identity metadata is inconsistent.');
      }

      transaction.delete(employeeReference);
      if (pinSnapshot.exists) transaction.delete(pinReference);
      if (phoneReference != null && phoneSnapshot!.exists) {
        transaction.delete(phoneReference);
      }
      transaction.update(counterReference, {
        'employeeCount': (counter['employeeCount'] as int) - 1,
        'lastMutation': 'employee_delete',
        'lastMutationId': employeeId,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });

    _employees = _employees
        .where((employee) => employee.id != employeeId)
        .toList();
    notifyListeners();
  }

  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    for (final subscription in _attendanceSubscriptions.values) {
      unawaited(subscription.cancel());
    }
    super.dispose();
  }
}
