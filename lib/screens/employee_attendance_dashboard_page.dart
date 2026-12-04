import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/attendance_record.dart';
import '../models/employee.dart';
import '../services/attendance_service.dart';
import '../themeData/colors.dart';
import 'package:tgsoft/widgets/global_loading_animation.dart';

class EmployeeAttendanceDashboardPage extends StatefulWidget {
  final Employee employee;
  final AttendanceService? attendanceService;

  const EmployeeAttendanceDashboardPage({
    super.key,
    required this.employee,
    this.attendanceService,
  });

  @override
  State<EmployeeAttendanceDashboardPage> createState() =>
      _EmployeeAttendanceDashboardPageState();
}

class _EmployeeAttendanceDashboardPageState
    extends State<EmployeeAttendanceDashboardPage> {
  late final AttendanceService _attendanceService;
  late final Stream<List<AttendanceRecord>> _recordsStream;
  late final Stream<bool> _activeStream;
  Timer? _summaryTimer;
  bool _isUpdating = false;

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

  Future<void> _recordAttendance({required bool checkIn}) async {
    setState(() => _isUpdating = true);
    try {
      if (checkIn) {
        await _attendanceService.checkIn(widget.employee);
      } else {
        await _attendanceService.checkOut(widget.employee);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            checkIn ? 'Check In Successful!' : 'Check Out Successful!',
          ),
          backgroundColor: Colors.green.shade600,
        ),
      );
    } catch (error) {
      if (!mounted) return;
      final message = error is StateError
          ? error.message
          : 'Unable to update attendance. Please try again.';
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    } finally {
      if (mounted) setState(() => _isUpdating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return Scaffold(
      backgroundColor: const Color(0xFFF4F8FC),
      appBar: AppBar(
        title: const Text('Attendance'),
        centerTitle: true,
        flexibleSpace: AppbarWidget(),
      ),
      body: StreamBuilder<List<AttendanceRecord>>(
        stream: _recordsStream,
        builder: (context, recordsSnapshot) {
          if (recordsSnapshot.hasError) {
            return _loadError('Unable to load attendance history.');
          }
          if (!recordsSnapshot.hasData) {
            return const Center(child: GlobalLoadingAnimation());
          }
          final records = recordsSnapshot.data!;
          return StreamBuilder<bool>(
            stream: _activeStream,
            builder: (context, activeSnapshot) {
              if (activeSnapshot.hasError) {
                return _loadError('Unable to load your attendance status.');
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
              final recent = records.isEmpty ? null : records.first;
              return ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  _employeeCard(isActive),
                  const SizedBox(height: 12),
                  _summaryCard(summary, now),
                  const SizedBox(height: 12),
                  _statusCard(isActive),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: _isUpdating || isActive
                              ? null
                              : () => _recordAttendance(checkIn: true),
                          icon: const Icon(Icons.login),
                          label: const Text('Check In'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.teal.shade600,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: _isUpdating || !isActive
                              ? null
                              : () => _recordAttendance(checkIn: false),
                          icon: const Icon(Icons.logout),
                          label: const Text('Check Out'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.red.shade600,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (_isUpdating) ...[
                    const SizedBox(height: 12),
                    const Center(child: GlobalLoadingAnimation()),
                  ],
                  const SizedBox(height: 20),
                  const Text(
                    'Recent Activity',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  if (recent == null)
                    const Card(
                      child: Padding(
                        padding: EdgeInsets.all(16),
                        child: Text('No attendance activity yet.'),
                      ),
                    )
                  else
                    _activityCard(recent),
                ],
              );
            },
          );
        },
      ),
    );
  }

  Widget _employeeCard(bool isActive) {
    return Card(
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: AppColors.brand100,
          child: Text(
            widget.employee.name.isEmpty
                ? '?'
                : widget.employee.name[0].toUpperCase(),
          ),
        ),
        title: Text(
          widget.employee.name,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Text(
          widget.employee.designation.isEmpty
              ? 'Employee'
              : widget.employee.designation,
        ),
        trailing: _statusChip(isActive),
      ),
    );
  }

  Widget _summaryCard(AttendanceSummary summary, DateTime month) {
    return Card(
      color: const Color(0xFFEAF3FD),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Row(
              children: [
                const Icon(Icons.calendar_month, color: AppColors.brand700),
                const SizedBox(width: 8),
                Text('This Month (${DateFormat('MMMM yyyy').format(month)})'),
              ],
            ),
            const Divider(height: 24),
            Row(
              children: [
                Expanded(
                  child: _summaryValue(
                    summary.daysAttended.toString(),
                    'Days Attended',
                    Icons.event_available,
                  ),
                ),
                const SizedBox(height: 48, child: VerticalDivider()),
                Expanded(
                  child: _summaryValue(
                    _decimalHours(summary.totalWorkingTime),
                    'Total Hours',
                    Icons.access_time,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _summaryValue(String value, String label, IconData icon) {
    return Column(
      children: [
        Icon(icon, color: AppColors.brand600),
        const SizedBox(height: 4),
        Text(
          value,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        Text(label, style: const TextStyle(fontSize: 12)),
      ],
    );
  }

  Widget _statusCard(bool isActive) {
    return Card(
      color: isActive ? const Color(0xFFE0F8EC) : const Color(0xFFE9EDF0),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              isActive ? Icons.check_circle : Icons.check_circle_outline,
              color: isActive ? Colors.green.shade700 : Colors.blueGrey,
            ),
            const SizedBox(width: 8),
            Text(
              'Status: ${isActive ? 'Active (Checked In)' : 'Checked Out'}',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: isActive
                    ? Colors.green.shade800
                    : Colors.blueGrey.shade800,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _activityCard(AttendanceRecord record) {
    final checkIn = record.checkInAt.toLocal();
    final checkOut = record.checkOutAt?.toLocal();
    final duration = record.checkOutAt == null
        ? DateTime.now().difference(record.checkInAt)
        : Duration(seconds: record.durationSeconds);
    return Card(
      child: ListTile(
        leading: const Icon(Icons.access_time, color: AppColors.brand700),
        title: Text(DateFormat('MMM d, yyyy · hh:mm a').format(checkIn)),
        subtitle: Text(
          checkOut == null
              ? 'Checked In · ${_decimalHours(duration)} hours'
              : 'Checked Out · ${DateFormat('hh:mm a').format(checkOut)} · '
                    '${_decimalHours(duration)} hours',
        ),
        isThreeLine: checkOut != null,
      ),
    );
  }

  Widget _statusChip(bool isActive) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: isActive ? const Color(0xFFC9F4DD) : Colors.grey.shade200,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      isActive ? 'Active' : 'Checked Out',
      style: TextStyle(
        color: isActive ? Colors.green.shade800 : Colors.blueGrey,
        fontWeight: FontWeight.w600,
      ),
    ),
  );

  Widget _loadError(String message) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Text(message, textAlign: TextAlign.center),
    ),
  );

  String _decimalHours(Duration duration) =>
      (duration.inSeconds / 3600).toStringAsFixed(2);
}
