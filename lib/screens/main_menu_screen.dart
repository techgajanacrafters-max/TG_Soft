import 'package:flutter/material.dart';
import 'package:tgsoft/screens/admin_pin_screen.dart';
import 'package:tgsoft/screens/employee_attendance_pin_screen.dart';
import 'package:tgsoft/themeData/colors.dart';

class MainMenuScreen extends StatelessWidget {
  const MainMenuScreen({super.key});

  Widget _menuButton({
    required BuildContext context,
    required String label,
    required IconData icon,
    required VoidCallback onPressed,
  }) {
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton.icon(
        onPressed: onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.brand500,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(vertical: 18),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        icon: Icon(icon, size: 28),
        label: Text(
          label,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: const Text('Main Menu'),
        centerTitle: true,
        flexibleSpace: AppbarWidget(),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Image.asset(
                    'assets/logo/tg logo.jpeg',
                    width: 120,
                    height: 120,
                    fit: BoxFit.contain,
                  ),
                  const SizedBox(height: 28),
                  _menuButton(
                    context: context,
                    label: 'Attendance',
                    icon: Icons.fingerprint,
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const EmployeeAttendancePinScreen(),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 18),
                  _menuButton(
                    context: context,
                    label: 'Dashboard',
                    icon: Icons.dashboard_rounded,
                    onPressed: () => Navigator.pushNamed(context, '/dashboard'),
                  ),
                  const SizedBox(height: 18),
                  _menuButton(
                    context: context,
                    label: 'Admin',
                    icon: Icons.admin_panel_settings_rounded,
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const AdminPinScreen(),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
