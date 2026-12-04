import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tgsoft/models/attendance_record.dart';
import 'package:tgsoft/models/employee.dart';
import 'package:tgsoft/screens/employee_attendance_dashboard_page.dart';
import 'package:tgsoft/screens/employee_details_page.dart';
import 'package:tgsoft/screens/main_menu_screen.dart';
import 'package:tgsoft/services/attendance_service.dart';
import 'package:tgsoft/widgets/product_image.dart';

void main() {
  testWidgets('main menu shows exactly the three required options', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: MainMenuScreen()));

    expect(find.text('Attendance'), findsOneWidget);
    expect(find.text('Dashboard'), findsOneWidget);
    expect(find.text('Admin'), findsOneWidget);
    expect(find.byType(ElevatedButton), findsNWidgets(3));
  });

  testWidgets('attendance opens the employee PIN entry screen', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: MainMenuScreen()));

    await tester.tap(find.text('Attendance'));
    await tester.pumpAndSettle();

    expect(find.text('Enter Your 3-Digit Employee PIN'), findsOneWidget);
  });

  testWidgets('admin opens the separate Admin PIN entry screen', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: MainMenuScreen()));

    await tester.tap(find.text('Admin'));
    await tester.pumpAndSettle();

    expect(find.text('Enter Admin PIN'), findsOneWidget);
    expect(find.text('Enter Your 3-Digit Employee PIN'), findsNothing);
  });

  testWidgets('employee details display all saved fields and attendance PIN', (
    tester,
  ) async {
    final employee = Employee(
      id: 'employee-1',
      name: 'Test Employee',
      phone: '5551234',
      email: 'employee@example.com',
      designation: 'Technician',
      address: 'Main Street',
      attendancePin: '007',
      shopId: 'shop-1',
      adminId: 'admin-1',
      createdAt: DateTime(2026, 1, 2),
    );

    await tester.pumpWidget(
      MaterialApp(home: EmployeeDetailsPage(employee: employee)),
    );

    expect(find.text('Employee Details'), findsOneWidget);
    expect(find.text('Test Employee'), findsOneWidget);
    expect(find.text('5551234'), findsOneWidget);
    expect(find.text('employee@example.com'), findsOneWidget);
    expect(find.text('Technician'), findsOneWidget);
    expect(find.text('Main Street'), findsOneWidget);
    expect(find.text('Employee Attendance PIN'), findsOneWidget);
    expect(find.text('007'), findsOneWidget);
    expect(find.text('employee-1'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('shop-1'), 300);
    expect(find.text('shop-1'), findsOneWidget);
    expect(find.text('admin-1'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Created At'), 300);
    expect(find.text('Created At'), findsOneWidget);
  });

  testWidgets('employee attendance dashboard provides check-in summary', (
    tester,
  ) async {
    final employee = Employee(
      id: 'employee-1',
      name: 'Test Employee',
      phone: '5551234',
      email: 'employee@example.com',
      designation: 'Technician',
      address: 'Main Street',
      attendancePin: '007',
      shopId: 'shop-1',
      adminId: 'owner-1',
      createdAt: DateTime(2026, 1, 2),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: EmployeeAttendanceDashboardPage(
          employee: employee,
          attendanceService: _EmptyAttendanceService(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Test Employee'), findsOneWidget);
    expect(find.text('Check In'), findsOneWidget);
    expect(find.text('Check Out'), findsOneWidget);
    expect(find.text('Status: Checked Out'), findsOneWidget);
    expect(find.text('0'), findsOneWidget);
    final checkOutButton = tester.widget<ElevatedButton>(
      find.widgetWithText(ElevatedButton, 'Check Out'),
    );
    expect(checkOutButton.onPressed, isNull);
  });

  testWidgets('missing product image uses the TGSoft logo asset', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: ProductImage(imagePath: null))),
    );

    final image = tester.widget<Image>(find.byType(Image));
    expect(image.image, isA<AssetImage>());
    expect((image.image as AssetImage).assetName, 'assets/logo/tg logo.jpeg');
  });
}

class _EmptyAttendanceService implements AttendanceService {
  @override
  Future<void> checkIn(Employee employee) async {}

  @override
  Future<void> checkOut(Employee employee) async {}

  @override
  Stream<bool> watchActiveStatus(Employee employee) => Stream.value(false);

  @override
  Stream<List<AttendanceRecord>> watchRecords(Employee employee) =>
      Stream.value(const []);
}
