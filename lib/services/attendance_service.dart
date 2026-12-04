import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/attendance_record.dart';
import '../models/employee.dart';

class AttendanceService {
  final FirebaseFirestore _firestore;
  final DateTime Function() _clock;

  AttendanceService({FirebaseFirestore? firestore, DateTime Function()? clock})
    : _firestore = firestore ?? FirebaseFirestore.instance,
      _clock = clock ?? DateTime.now;

  Stream<List<AttendanceRecord>> watchRecords(Employee employee) {
    return _firestore
        .collection('attendance_records')
        .where('employeeId', isEqualTo: employee.id)
        .where('shopId', isEqualTo: employee.shopId)
        .where('adminId', isEqualTo: employee.adminId)
        .snapshots()
        .map((snapshot) {
          final records = snapshot.docs
              .map((doc) => AttendanceRecord.fromJson(doc.data(), doc.id))
              .toList();
          records.sort((a, b) => b.checkInAt.compareTo(a.checkInAt));
          return records;
        });
  }

  Stream<bool> watchActiveStatus(Employee employee) {
    return _firestore
        .collection('attendance_active')
        .doc(employee.id)
        .snapshots()
        .map((snapshot) {
          final data = snapshot.data();
          return snapshot.exists &&
              data?['employeeId'] == employee.id &&
              data?['shopId'] == employee.shopId &&
              data?['adminId'] == employee.adminId;
        });
  }

  Future<void> checkIn(Employee employee) async {
    final now = _clock();
    final activeReference = _firestore
        .collection('attendance_active')
        .doc(employee.id);
    final employeeReference = _firestore
        .collection('employees')
        .doc(employee.id);
    final recordReference = _firestore.collection('attendance_records').doc();

    await _firestore.runTransaction((transaction) async {
      final activeSnapshot = await transaction.get(activeReference);
      final employeeSnapshot = await transaction.get(employeeReference);
      final employeeData = employeeSnapshot.data();
      if (!employeeSnapshot.exists ||
          employeeData == null ||
          employeeData['shopId'] != employee.shopId ||
          employeeData['adminId'] != employee.adminId) {
        throw StateError('This employee is not assigned to this business.');
      }
      if (activeSnapshot.exists) {
        throw StateError('You are already checked in.');
      }

      final dateKey =
          '${now.year.toString().padLeft(4, '0')}-'
          '${now.month.toString().padLeft(2, '0')}-'
          '${now.day.toString().padLeft(2, '0')}';
      transaction.set(recordReference, {
        'employeeId': employee.id,
        'employeeName': employee.name,
        'shopId': employee.shopId,
        'adminId': employee.adminId,
        'dateKey': dateKey,
        'checkInAt': Timestamp.fromDate(now),
        'checkOutAt': null,
        'durationSeconds': 0,
        'status': 'active',
        'createdAt': Timestamp.fromDate(now),
        'updatedAt': Timestamp.fromDate(now),
      });
      transaction.set(activeReference, {
        'employeeId': employee.id,
        'shopId': employee.shopId,
        'adminId': employee.adminId,
        'attendanceId': recordReference.id,
        'createdAt': Timestamp.fromDate(now),
      });
    });
  }

  Future<void> checkOut(Employee employee) async {
    final now = _clock();
    final activeReference = _firestore
        .collection('attendance_active')
        .doc(employee.id);

    await _firestore.runTransaction((transaction) async {
      final activeSnapshot = await transaction.get(activeReference);
      final activeData = activeSnapshot.data();
      if (!activeSnapshot.exists ||
          activeData == null ||
          activeData['employeeId'] != employee.id ||
          activeData['shopId'] != employee.shopId ||
          activeData['adminId'] != employee.adminId) {
        throw StateError('You are not currently checked in.');
      }

      final attendanceId = activeData['attendanceId'] as String?;
      if (attendanceId == null || attendanceId.isEmpty) {
        throw StateError('The active attendance session is invalid.');
      }
      final recordReference = _firestore
          .collection('attendance_records')
          .doc(attendanceId);
      final recordSnapshot = await transaction.get(recordReference);
      final recordData = recordSnapshot.data();
      if (!recordSnapshot.exists ||
          recordData == null ||
          recordData['employeeId'] != employee.id ||
          recordData['shopId'] != employee.shopId ||
          recordData['adminId'] != employee.adminId ||
          recordData['checkOutAt'] != null) {
        throw StateError('The active attendance session is invalid.');
      }

      final checkInValue = recordData['checkInAt'];
      final checkInAt = checkInValue is Timestamp
          ? checkInValue.toDate()
          : checkInValue is DateTime
          ? checkInValue
          : null;
      if (checkInAt == null || !now.isAfter(checkInAt)) {
        throw StateError('Check-out time must be after check-in time.');
      }

      transaction.update(recordReference, {
        'checkOutAt': Timestamp.fromDate(now),
        'durationSeconds': now.difference(checkInAt).inSeconds,
        'status': 'checkedOut',
        'updatedAt': Timestamp.fromDate(now),
      });
      transaction.delete(activeReference);
    });
  }
}
