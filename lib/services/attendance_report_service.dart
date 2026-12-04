import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../models/attendance_record.dart';
import '../models/employee.dart';

class AttendanceReportService {
  Future<void> download({
    required Employee employee,
    required List<AttendanceRecord> records,
    required AttendanceSummary summary,
    required DateTime month,
    required bool isActive,
  }) async {
    final safeName = employee.name.trim().replaceAll(
      RegExp(r'[^A-Za-z0-9_-]+'),
      '_',
    );
    final bytes = await buildPdf(
      employee: employee,
      records: records,
      summary: summary,
      month: month,
      isActive: isActive,
    );
    await Printing.layoutPdf(
      name: '${safeName.isEmpty ? 'employee' : safeName}_attendance.pdf',
      onLayout: (_) async => bytes,
    );
  }

  Future<Uint8List> buildPdf({
    required Employee employee,
    required List<AttendanceRecord> records,
    required AttendanceSummary summary,
    required DateTime month,
    required bool isActive,
  }) async {
    final document = pw.Document();
    final regularFont = pw.Font.ttf(
      await rootBundle.load('assets/fonts/Roboto-Regular.ttf'),
    );
    final tamilFont = pw.Font.ttf(
      await rootBundle.load('assets/fonts/NotoSansTamil-Regular.ttf'),
    );
    final monthLabel = DateFormat('MMMM yyyy').format(month);
    final dateFormat = DateFormat('dd MMM yyyy');
    final timeFormat = DateFormat('hh:mm a');
    final sortedRecords = records.toList()
      ..sort((a, b) => a.checkInAt.compareTo(b.checkInAt));

    document.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        theme: pw.ThemeData.withFont(
          base: regularFont,
          bold: regularFont,
        ).copyWith(
          defaultTextStyle: pw.TextStyle(fontFallback: [tamilFont]),
        ),
        build: (context) => [
          pw.Text(
            'Employee Attendance Report',
            style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 8),
          pw.Text(employee.name, style: const pw.TextStyle(fontSize: 14)),
          pw.Text(
            'Role: ${employee.designation.isEmpty ? '-' : employee.designation}',
          ),
          pw.Text('Phone: ${employee.phone.isEmpty ? '-' : employee.phone}'),
          pw.Text('Email: ${employee.email.isEmpty ? '-' : employee.email}'),
          pw.Text(
            'Address: ${employee.address.isEmpty ? '-' : employee.address}',
          ),
          pw.Text('Employee ID: ${employee.id}'),
          pw.Text('Shop ID: ${employee.shopId}'),
          pw.SizedBox(height: 16),
          pw.Text(
            'This Month Summary - $monthLabel',
            style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold),
          ),
          pw.Text('Total days: ${summary.daysAttended}'),
          pw.Text('Total hours: ${_formatDuration(summary.totalWorkingTime)}'),
          pw.Text(
            'Current status: ${isActive ? 'Active (Checked In)' : 'Checked Out'}',
          ),
          pw.SizedBox(height: 16),
          pw.Text(
            'Attendance History',
            style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 8),
          if (sortedRecords.isEmpty)
            pw.Text('No attendance records have been saved.')
          else
            pw.TableHelper.fromTextArray(
              headers: const ['Date', 'Check In', 'Check Out', 'Hours'],
              data: sortedRecords.map((record) {
                final checkOut = record.checkOutAt?.toLocal();
                final duration = record.checkOutAt == null
                    ? DateTime.now().difference(record.checkInAt)
                    : Duration(seconds: record.durationSeconds);
                return [
                  dateFormat.format(record.checkInAt.toLocal()),
                  timeFormat.format(record.checkInAt.toLocal()),
                  checkOut == null ? 'Active' : timeFormat.format(checkOut),
                  _formatDuration(duration),
                ];
              }).toList(),
              headerStyle: pw.TextStyle(
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.white,
              ),
              headerDecoration: const pw.BoxDecoration(
                color: PdfColors.teal700,
              ),
              cellStyle: const pw.TextStyle(fontSize: 9),
              cellPadding: const pw.EdgeInsets.all(6),
            ),
        ],
      ),
    );
    return document.save();
  }
}

String _formatDuration(Duration duration) {
  final hours = duration.inHours;
  final minutes = duration.inMinutes.remainder(60);
  return '$hours h ${minutes.toString().padLeft(2, '0')} m';
}
