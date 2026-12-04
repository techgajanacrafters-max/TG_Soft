import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:tgsoft/models/employee.dart';
import 'package:tgsoft/providers/business_owner_provider.dart';
import 'package:tgsoft/screens/employee_attendance_dashboard_page.dart';
import 'package:tgsoft/themeData/colors.dart';
import 'package:provider/provider.dart';
import 'package:tgsoft/widgets/global_loading_animation.dart';

class EmployeeAttendancePinScreen extends StatefulWidget {
  final FirebaseFirestore? firestore;

  const EmployeeAttendancePinScreen({super.key, this.firestore});

  @override
  State<EmployeeAttendancePinScreen> createState() =>
      _EmployeeAttendancePinScreenState();
}

class _EmployeeAttendancePinScreenState
    extends State<EmployeeAttendancePinScreen> {
  FirebaseFirestore get _firestore =>
      widget.firestore ?? FirebaseFirestore.instance;
  final List<String> _digits = [
    '1',
    '2',
    '3',
    '4',
    '5',
    '6',
    '7',
    '8',
    '9',
    '0',
  ];
  String _enteredPin = '';
  bool _isVerifying = false;
  String? _errorMessage;

  Future<void> _onNumberPressed(String value) async {
    if (_enteredPin.length >= 3 || _isVerifying) return;

    setState(() {
      _enteredPin += value;
      _errorMessage = null;
    });

    if (_enteredPin.length == 3) {
      await _verifyPin();
    }
  }

  Future<void> _verifyPin() async {
    final ownerProvider = context.read<BusinessOwnerProvider>();
    final shopId = ownerProvider.shopId;
    final adminId = FirebaseAuth.instance.currentUser?.uid;

    if (shopId == null || shopId.isEmpty || adminId == null) {
      setState(() {
        _enteredPin = '';
        _errorMessage = 'Business owner session is unavailable.';
        _isVerifying = false;
      });
      return;
    }

    setState(() => _isVerifying = true);

    try {
      final snapshot = await _firestore
          .collection('employees')
          .where('shopId', isEqualTo: shopId)
          .where('adminId', isEqualTo: adminId)
          .where('attendancePin', isEqualTo: _enteredPin)
          .limit(1)
          .get();

      if (!mounted) return;

      if (snapshot.docs.isEmpty) {
        setState(() {
          _enteredPin = '';
          _errorMessage = 'Invalid employee attendance PIN.';
          _isVerifying = false;
        });
        return;
      }

      final employeeDocument = snapshot.docs.first;
      final employee = Employee.fromJson(
        employeeDocument.data(),
        employeeDocument.id,
      );

      setState(() {
        _enteredPin = '';
        _errorMessage = null;
        _isVerifying = false;
      });

      if (!mounted) return;

      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => EmployeeAttendanceDashboardPage(employee: employee),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _enteredPin = '';
        _errorMessage = 'Unable to verify attendance PIN. Please try again.';
        _isVerifying = false;
      });
    }
  }

  void _deleteDigit() {
    if (_enteredPin.isEmpty || _isVerifying) return;
    setState(() {
      _enteredPin = _enteredPin.substring(0, _enteredPin.length - 1);
      _errorMessage = null;
    });
  }

  Widget _pinDot(bool active) {
    return Container(
      width: 16,
      height: 16,
      margin: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: active ? AppColors.brand600 : Colors.white,
        border: Border.all(color: AppColors.brand600),
        shape: BoxShape.circle,
      ),
    );
  }

  Widget _keyPadButton(String value) {
    return InkWell(
      onTap: _isVerifying ? null : () => _onNumberPressed(value),
      borderRadius: BorderRadius.circular(18),
      child: Container(
        height: 68,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.brand400),
        ),
        child: Center(
          child: Text(
            value,
            style: const TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.bold,
              color: AppColors.brand700,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Attendance PIN'),
        centerTitle: true,
        flexibleSpace: AppbarWidget(),
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Image.asset(
                      'assets/logo/tg logo.jpeg',
                      width: 100,
                      height: 100,
                      fit: BoxFit.contain,
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Enter Your 3-Digit Employee PIN',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                        color: AppColors.brand700,
                      ),
                    ),
                    const SizedBox(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: List.generate(3, (index) {
                        return _pinDot(index < _enteredPin.length);
                      }),
                    ),
                    if (_errorMessage != null) ...[
                      const SizedBox(height: 18),
                      Text(
                        _errorMessage!,
                        style: const TextStyle(
                          color: Colors.red,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    const SizedBox(height: 28),
                    GridView.count(
                      crossAxisCount: 3,
                      shrinkWrap: true,
                      mainAxisSpacing: 16,
                      crossAxisSpacing: 16,
                      childAspectRatio: 1.5,
                      children: [
                        ..._digits.map((digit) => _keyPadButton(digit)),
                        InkWell(
                          onTap: _isVerifying ? null : _deleteDigit,
                          borderRadius: BorderRadius.circular(18),
                          child: Container(
                            height: 68,
                            decoration: BoxDecoration(
                              color: AppColors.brand50,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(color: AppColors.brand300),
                            ),
                            child: const Center(
                              child: Icon(
                                Icons.backspace_outlined,
                                color: AppColors.brand700,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    if (_isVerifying)
                      const SizedBox(
                        width: 24,
                        height: 24,
                        child: GlobalLoadingAnimation(strokeWidth: 2),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
