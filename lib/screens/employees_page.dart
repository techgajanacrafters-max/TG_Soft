import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/employee.dart';
import '../providers/employee_provider.dart';
import '../services/attendance_service.dart';
import '../themeData/colors.dart';
import 'employee_attendance_details_page.dart';
import 'employee_details_page.dart';
import 'employee_form_page.dart';
import 'package:tgsoft/widgets/global_loading_animation.dart';

class EmployeesPage extends StatefulWidget {
  const EmployeesPage({super.key});

  @override
  State<EmployeesPage> createState() => _EmployeesPageState();
}

class _EmployeesPageState extends State<EmployeesPage> {
  final Set<String> _deletingEmployeeIds = {};

  void _openEmployeeForm(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const EmployeeFormPage()),
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    EmployeeProvider provider,
    Employee employee,
  ) async {
    final shouldDelete = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete employee?'),
        content: Text(
          'Delete ${employee.name}? Historical invoices will be kept.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (shouldDelete != true || !context.mounted) return;

    setState(() => _deletingEmployeeIds.add(employee.id));
    try {
      await provider.deleteEmployee(employee.id);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Employee deleted successfully.')),
      );
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Unable to delete employee: $error')),
      );
    } finally {
      if (mounted) setState(() => _deletingEmployeeIds.remove(employee.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey.shade50,
      appBar: AppBar(
        title: const Text('Employees'),
        centerTitle: true,
        flexibleSpace: AppbarWidget(),
        actions: [
          IconButton(
            onPressed: () => _openEmployeeForm(context),
            icon: const Icon(Icons.person_add_alt_1),
            tooltip: 'Add Employee',
          ),
        ],
      ),
      body: Consumer<EmployeeProvider>(
        builder: (context, provider, _) {
          if (provider.isLoading && provider.employees.isEmpty) {
            return const Center(child: GlobalLoadingAnimation());
          }
          if (provider.errorMessage != null && provider.employees.isEmpty) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(provider.errorMessage!, textAlign: TextAlign.center),
                  TextButton(
                    onPressed: provider.retry,
                    child: const Text('Retry'),
                  ),
                ],
              ),
            );
          }
          if (provider.employees.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.people_outline,
                      size: 64,
                      color: Colors.grey.shade400,
                    ),
                    const SizedBox(height: 12),
                    const Text('No employees have been added yet.'),
                    const SizedBox(height: 12),
                    ElevatedButton.icon(
                      onPressed: () => _openEmployeeForm(context),
                      icon: const Icon(Icons.person_add_alt_1),
                      label: const Text('Add Employees'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.brand600,
                        foregroundColor: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }
          return RefreshIndicator(
            onRefresh: () async => provider.retry(),
            child: ListView.separated(
              padding: const EdgeInsets.all(12),
              itemCount: provider.employees.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final employee = provider.employees[index];
                final isActive = provider.isEmployeeActive(employee.id);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (isActive)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.green.shade100,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(12),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.circle,
                              size: 10,
                              color: Colors.green.shade700,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Active · Checked In',
                              style: TextStyle(
                                color: Colors.green.shade800,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    Card(
                      margin: EdgeInsets.zero,
                      elevation: 2,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: const BorderSide(color: AppColors.brand400),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ListTile(
                            leading: CircleAvatar(
                              backgroundColor: AppColors.brand100,
                              child: Text(
                                employee.name.isEmpty
                                    ? '?'
                                    : employee.name[0].toUpperCase(),
                                style: const TextStyle(
                                  color: AppColors.brand700,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            title: Text(
                              employee.name,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (employee.designation.isNotEmpty)
                                  Text(employee.designation),
                                if (employee.phone.isNotEmpty)
                                  Text(employee.phone),
                                if (employee.email.isNotEmpty)
                                  Text(employee.email),
                                if (!isActive) const Text('Not Checked In'),
                              ],
                            ),
                            trailing: _deletingEmployeeIds.contains(employee.id)
                                ? const SizedBox(
                                    width: 24,
                                    height: 24,
                                    child: GlobalLoadingAnimation(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : IconButton(
                                    tooltip: 'Delete employee',
                                    icon: const Icon(
                                      Icons.delete_outline,
                                      color: Colors.red,
                                    ),
                                    onPressed: () => _confirmDelete(
                                      context,
                                      provider,
                                      employee,
                                    ),
                                  ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                            child: Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton.icon(
                                    onPressed: () => Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => EmployeeDetailsPage(
                                          employee: employee,
                                        ),
                                      ),
                                    ),
                                    icon: const Icon(Icons.person_outline),
                                    label: const Text('View Details'),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: ElevatedButton.icon(
                                    onPressed: () => Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) =>
                                            EmployeeAttendanceDetailsPage(
                                              employee: employee,
                                              attendanceService:
                                                  AttendanceService(),
                                            ),
                                      ),
                                    ),
                                    icon: const Icon(Icons.calendar_month),
                                    label: const Text('View Attendance'),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: AppColors.brand600,
                                      foregroundColor: Colors.white,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          );
        },
      ),
    );
  }
}
