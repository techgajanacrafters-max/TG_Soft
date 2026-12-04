import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/attendance_record.dart';
import '../models/employee.dart';
import '../services/attendance_report_service.dart';
import '../services/attendance_service.dart';
import '../themeData/colors.dart';
import 'package:tgsoft/widgets/global_loading_animation.dart';

class EmployeeAttendanceDetailsPage extends StatefulWidget {
  final Employee employee;
  final AttendanceService? attendanceService;

  const EmployeeAttendanceDetailsPage({
    super.key,
    required this.employee,
    this.attendanceService,
  });

  @override
  State<EmployeeAttendanceDetailsPage> createState() =>
      _EmployeeAttendanceDetailsPageState();
}

class _EmployeeAttendanceDetailsPageState
    extends State<EmployeeAttendanceDetailsPage> {
  late final AttendanceService _attendanceService;
  late final Stream<List<AttendanceRecord>> _recordsStream;
  late final Stream<bool> _activeStream;
  Timer? _summaryTimer;
  bool _isDownloading = false;

  @override
  void initState() {
    super.initState();
    _attendanceService = widget.attendanceService ?? AttendanceService();
    _recordsStream = _attendanceService.watchRecords(widget.employee);
    _activeStream = _attendanceService.watchActiveStatus(widget.employee);
    _summaryTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _summaryTimer?.cancel();
    super.dispose();
  }

  Future<void> _download(
    List<AttendanceRecord> records,
    AttendanceSummary summary,
    DateTime month,
    bool isActive,
  ) async {
    setState(() => _isDownloading = true);
    try {
      await AttendanceReportService().download(
        employee: widget.employee,
        records: records,
        summary: summary,
        month: month,
        isActive: isActive,
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Unable to download attendance report: $error')),
      );
    } finally {
      if (mounted) setState(() => _isDownloading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return Scaffold(
      backgroundColor: Colors.grey.shade50,
      appBar: AppBar(
        title: const Text('Attendance Report'),
        centerTitle: true,
        flexibleSpace: AppbarWidget(),
      ),
      body: StreamBuilder<List<AttendanceRecord>>(
        stream: _recordsStream,
        builder: (context, recordsSnapshot) {
          if (recordsSnapshot.hasError) {
            return _message('Unable to load attendance history.');
          }
          if (!recordsSnapshot.hasData) {
            return const Center(child: GlobalLoadingAnimation());
          }
          final records = recordsSnapshot.data!;
          return StreamBuilder<bool>(
            stream: _activeStream,
            builder: (context, activeSnapshot) {
              if (activeSnapshot.hasError) {
                return _message('Unable to load employee attendance status.');
              }
              if (!activeSnapshot.hasData) {
                return const Center(child: GlobalLoadingAnimation());
              }
              final isActive = activeSnapshot.data!;
              final summary = AttendanceSummary.forMonth(
                records,
                now,
                now: now,
              );
              return ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  _employeeHeader(),
                  const SizedBox(height: 12),
                  _summary(summary, now, isActive),
                  const SizedBox(height: 12),
                  ElevatedButton.icon(
                    onPressed: _isDownloading
                        ? null
                        : () => _download(records, summary, now, isActive),
                    icon: _isDownloading
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: GlobalLoadingAnimation(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.download),
                    label: const Text('Download PDF'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.brand600,
                      foregroundColor: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'Attendance History',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  if (records.isEmpty)
                    const Card(
                      child: Padding(
                        padding: EdgeInsets.all(16),
                        child: Text('No attendance records have been saved.'),
                      ),
                    )
                  else
                    ...records.map(_attendanceCard),
                ],
              );
            },
          );
        },
      ),
    );
  }

  Widget _employeeHeader() => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.employee.name,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          if (widget.employee.designation.isNotEmpty)
            Text(widget.employee.designation),
          if (widget.employee.phone.isNotEmpty)
            Text('Phone: ${widget.employee.phone}'),
          if (widget.employee.email.isNotEmpty)
            Text('Email: ${widget.employee.email}'),
          if (widget.employee.address.isNotEmpty)
            Text('Address: ${widget.employee.address}'),
          Text('Employee ID: ${widget.employee.id}'),
          Text('Shop ID: ${widget.employee.shopId}'),
        ],
      ),
    ),
  );

  Widget _summary(
    AttendanceSummary summary,
    DateTime month,
    bool isActive,
  ) => Card(
    color: const Color(0xFFEAF3FD),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            DateFormat('MMMM yyyy').format(month),
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Text('Total attendance days: ${summary.daysAttended}'),
          Text(
            'Total working hours: ${_decimalHours(summary.totalWorkingTime)}',
          ),
          Text(
            'Current status: ${isActive ? 'Active (Checked In)' : 'Checked Out'}',
          ),
        ],
      ),
    ),
  );

  Widget _attendanceCard(AttendanceRecord record) {
    final checkIn = record.checkInAt.toLocal();
    final checkOut = record.checkOutAt?.toLocal();
    final duration = record.checkOutAt == null
        ? DateTime.now().difference(record.checkInAt)
        : Duration(seconds: record.durationSeconds);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              DateFormat('EEE, dd MMM yyyy').format(checkIn),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            Text('Check In: ${DateFormat('hh:mm a').format(checkIn)}'),
            Text(
              'Check Out: ${checkOut == null ? 'Active (Checked In)' : DateFormat('hh:mm a').format(checkOut)}',
            ),
            Text('Working time: ${_decimalHours(duration)} hours'),
          ],
        ),
      ),
    );
  }

  Widget _message(String message) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Text(message, textAlign: TextAlign.center),
    ),
  );

  String _decimalHours(Duration duration) =>
      (duration.inSeconds / 3600).toStringAsFixed(2);
}
