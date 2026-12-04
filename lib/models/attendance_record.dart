import 'package:cloud_firestore/cloud_firestore.dart';

class AttendanceRecord {
  final String id;
  final String employeeId;
  final String employeeName;
  final String shopId;
  final String adminId;
  final String dateKey;
  final DateTime checkInAt;
  final DateTime? checkOutAt;
  final int durationSeconds;

  const AttendanceRecord({
    required this.id,
    required this.employeeId,
    required this.employeeName,
    required this.shopId,
    required this.adminId,
    required this.dateKey,
    required this.checkInAt,
    required this.checkOutAt,
    required this.durationSeconds,
  });

  factory AttendanceRecord.fromJson(
    Map<String, dynamic> json,
    String id,
  ) {
    return AttendanceRecord(
      id: id,
      employeeId: json['employeeId'] as String? ?? '',
      employeeName: json['employeeName'] as String? ?? '',
      shopId: json['shopId'] as String? ?? '',
      adminId: json['adminId'] as String? ?? '',
      dateKey: json['dateKey'] as String? ?? '',
      checkInAt:
          _asDateTime(json['checkInAt']) ??
          DateTime.fromMillisecondsSinceEpoch(0),
      checkOutAt: _asDateTime(json['checkOutAt']),
      durationSeconds: json['durationSeconds'] as int? ?? 0,
    );
  }

  static DateTime? _asDateTime(Object? value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value);
    return null;
  }
}

class AttendanceSummary {
  final int daysAttended;
  final Duration totalWorkingTime;

  const AttendanceSummary({
    required this.daysAttended,
    required this.totalWorkingTime,
  });

  factory AttendanceSummary.forMonth(
    Iterable<AttendanceRecord> records,
    DateTime month, {
    DateTime? now,
  }
  ) {
    final currentTime = now ?? DateTime.now();
    final monthRecords = records.where((record) {
      final localCheckIn = record.checkInAt.toLocal();
      return localCheckIn.year == month.year && localCheckIn.month == month.month;
    });
    final attendedDays = <String>{};
    var totalSeconds = 0;
    for (final record in monthRecords) {
      attendedDays.add(record.dateKey);
      final seconds = record.checkOutAt == null
          ? currentTime.difference(record.checkInAt).inSeconds
          : record.durationSeconds;
      if (seconds > 0) totalSeconds += seconds;
    }
    return AttendanceSummary(
      daysAttended: attendedDays.length,
      totalWorkingTime: Duration(seconds: totalSeconds),
    );
  }
}
