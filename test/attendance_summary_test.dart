import 'package:flutter_test/flutter_test.dart';
import 'package:tgsoft/models/attendance_record.dart';
import 'package:tgsoft/models/employee.dart';
import 'package:tgsoft/services/attendance_report_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final records = [
    _record(
      id: 'nov-16-a',
      dateKey: '2026-11-16',
      checkInAt: DateTime(2026, 11, 16, 8),
      durationSeconds: const Duration(hours: 8).inSeconds,
      checkOutAt: DateTime(2026, 11, 16, 16),
    ),
    _record(
      id: 'nov-16-b',
      dateKey: '2026-11-16',
      checkInAt: DateTime(2026, 11, 16, 17),
      durationSeconds: const Duration(hours: 1).inSeconds,
      checkOutAt: DateTime(2026, 11, 16, 18),
    ),
    _record(
      id: 'nov-17',
      dateKey: '2026-11-17',
      checkInAt: DateTime(2026, 11, 17, 10),
      durationSeconds: 0,
      checkOutAt: null,
    ),
    _record(
      id: 'oct-31',
      dateKey: '2026-10-31',
      checkInAt: DateTime(2026, 10, 31, 8),
      durationSeconds: const Duration(hours: 8).inSeconds,
      checkOutAt: DateTime(2026, 10, 31, 16),
    ),
  ];

  test('monthly totals count unique local days and include active time', () {
    final summary = AttendanceSummary.forMonth(
      records,
      DateTime(2026, 11, 1),
      now: DateTime(2026, 11, 17, 12),
    );

    expect(summary.daysAttended, 2);
    expect(summary.totalWorkingTime, const Duration(hours: 11));
  });

  test('builds a PDF with the selected employee attendance history', () async {
    final bytes = await AttendanceReportService().buildPdf(
      employee: Employee(
        id: 'employee-1',
        name: 'Test Employee',
        phone: '5550100',
        email: 'employee@example.com',
        designation: 'Technician',
        address: 'Main Street',
        attendancePin: '007',
        shopId: 'shop-1',
        adminId: 'owner-1',
        createdAt: DateTime(2026, 1, 1),
      ),
      records: records,
      summary: AttendanceSummary.forMonth(
        records,
        DateTime(2026, 11, 1),
        now: DateTime(2026, 11, 17, 12),
      ),
      month: DateTime(2026, 11, 17),
      isActive: true,
    );

    expect(bytes, isNotEmpty);
    expect(String.fromCharCodes(bytes.take(4)), '%PDF');
  });
}

AttendanceRecord _record({
  required String id,
  required String dateKey,
  required DateTime checkInAt,
  required int durationSeconds,
  required DateTime? checkOutAt,
}) {
  return AttendanceRecord(
    id: id,
    employeeId: 'employee-1',
    employeeName: 'Test Employee',
    shopId: 'shop-1',
    adminId: 'owner-1',
    dateKey: dateKey,
    checkInAt: checkInAt,
    checkOutAt: checkOutAt,
    durationSeconds: durationSeconds,
  );
}
