import 'package:flutter/material.dart';
import 'package:tgsoft/screens/auth/business_owner_login_popup.dart';
import 'package:tgsoft/themeData/colors.dart';

/// Shown when the user is NOT authenticated.
/// Displays the app's branded landing background with the Login popup
/// automatically shown on top. The popup cannot be dismissed without login.
class HomeWithLoginOverlay extends StatefulWidget {
  const HomeWithLoginOverlay({super.key, this.message});

  final String? message;

  @override
  State<HomeWithLoginOverlay> createState() => _HomeWithLoginOverlayState();
}

class _HomeWithLoginOverlayState extends State<HomeWithLoginOverlay> {
  @override
  void initState() {
    super.initState();
    // Show the login popup after the first frame renders
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _showLoginPopup();
    });
  }

  void _showLoginPopup() {
    showDialog(
      context: context,
      barrierDismissible: false, // cannot dismiss without logging in
      builder: (_) => BusinessOwnerLoginPopup(initialError: widget.message),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Branded landing page as background behind the popup
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              height: 280,
              width: double.infinity,
              decoration: const BoxDecoration(
                image: DecorationImage(
                  image: AssetImage('assets/logo/tg logo.jpeg'),
                  fit: BoxFit.contain,
                ),
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Welcome',
              style: TextStyle(
                color: Colors.black87,
                fontSize: 30,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Please log in to continue',
              style: TextStyle(color: AppColors.brand600, fontSize: 16),
            ),
          ],
        ),
      ),
    );
  }
}
