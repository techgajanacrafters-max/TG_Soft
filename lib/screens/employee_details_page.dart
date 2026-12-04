import 'package:flutter/material.dart';

import '../models/employee.dart';
import '../themeData/colors.dart';

class EmployeeDetailsPage extends StatelessWidget {
  final Employee employee;

  const EmployeeDetailsPage({super.key, required this.employee});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey.shade50,
      appBar: AppBar(
        title: const Text('Employee Details'),
        centerTitle: true,
        flexibleSpace: AppbarWidget(),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _detail('Name', employee.name),
          _detail('Phone', employee.phone),
          _detail('Email', employee.email),
          _detail('Designation', employee.designation),
          _detail('Address', employee.address),
          _detail('Employee Attendance PIN', employee.attendancePin),
          _detail('Employee ID', employee.id),
          _detail('Shop ID', employee.shopId),
          _detail('Admin ID', employee.adminId),
          _detail('Created At', employee.createdAt.toLocal().toString()),
        ],
      ),
    );
  }

  Widget _detail(String label, String value) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        title: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(value.isEmpty ? '-' : value),
      ),
    );
  }
}
