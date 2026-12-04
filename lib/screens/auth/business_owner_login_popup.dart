import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/business_owner_provider.dart';
import '../../themeData/colors.dart';
import 'package:tgsoft/widgets/global_loading_animation.dart';

/// Shows the Business Owner login popup.
///
/// Usage:
///   showDialog(
///     context: context,
///     barrierDismissible: false,
///     builder: (_) => const BusinessOwnerLoginPopup(),
///   );
class BusinessOwnerLoginPopup extends StatefulWidget {
  const BusinessOwnerLoginPopup({super.key, this.initialError});

  final String? initialError;

  @override
  State<BusinessOwnerLoginPopup> createState() =>
      _BusinessOwnerLoginPopupState();
}

class _BusinessOwnerLoginPopupState extends State<BusinessOwnerLoginPopup> {
  // ── Login controllers ──────────────────────────────────────────────────────
  final _loginEmailCtrl = TextEditingController();
  final _loginPasswordCtrl = TextEditingController();
  bool _loginObscure = true;
  String? _loginError;

  @override
  void initState() {
    super.initState();
    _loginError = widget.initialError;
  }

  @override
  void dispose() {
    _loginEmailCtrl.dispose();
    _loginPasswordCtrl.dispose();
    super.dispose();
  }

  // ── Login ──────────────────────────────────────────────────────────────────
  Future<void> _doLogin() async {
    setState(() => _loginError = null);

    final email = _loginEmailCtrl.text.trim();
    final pass = _loginPasswordCtrl.text.trim();

    if (email.isEmpty || pass.isEmpty) {
      setState(
        () => _loginError = 'Please enter your email/mobile and password.',
      );
      return;
    }

    final provider = Provider.of<BusinessOwnerProvider>(context, listen: false);
    final success = await provider.signIn(email, pass);

    if (!mounted) return;

    if (success) {
      Navigator.of(
        context,
      ).pop(); // close popup → AuthWrapper displays MainScreen (Home/Dashboard)
    } else {
      setState(() => _loginError = provider.errorMessage);
    }
  }

  // ── Build ──────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: Consumer<BusinessOwnerProvider>(
        builder: (context, provider, _) {
          return _buildLoginCard(provider);
        },
      ),
    );
  }

  // ── LOGIN CARD ─────────────────────────────────────────────────────────────
  Widget _buildLoginCard(BusinessOwnerProvider provider) {
    return SingleChildScrollView(
      child: Card(
        elevation: 8,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: AppColors.brand500, width: 2),
        ),
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Header icon + title
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: AppColors.brand500.withOpacity(0.12),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.business_center_rounded,
                  size: 36,
                  color: AppColors.brand500,
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'Business Owner Login',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: Colors.black87,
                ),
              ),
              const SizedBox(height: 24),

              // Email / Mobile
              _buildTextField(
                controller: _loginEmailCtrl,
                label: 'Email Address or Mobile Number',
                icon: Icons.person_outline,
                keyboardType: TextInputType.emailAddress,
              ),
              const SizedBox(height: 16),

              // Password
              _buildPasswordField(
                controller: _loginPasswordCtrl,
                label: 'Password',
                obscure: _loginObscure,
                onToggle: () => setState(() => _loginObscure = !_loginObscure),
              ),
              const SizedBox(height: 10),

              // Error message
              if (_loginError != null) _buildError(_loginError!),

              const SizedBox(height: 16),

              // Login button
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.brand500,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: provider.isLoading ? null : _doLogin,
                  child: provider.isLoading
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: GlobalLoadingAnimation(
                            color: Colors.white,
                            strokeWidth: 2,
                          ),
                        )
                      : const Text(
                          'Login',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── Shared field builders ──────────────────────────────────────────────────
  Widget _buildTextField({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    TextInputType keyboardType = TextInputType.text,
  }) {
    return TextField(
      controller: controller,
      keyboardType: keyboardType,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon, color: AppColors.brand500, size: 20),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Colors.black26),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: AppColors.brand500, width: 1.5),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
      ),
    );
  }

  Widget _buildPasswordField({
    required TextEditingController controller,
    required String label,
    required bool obscure,
    required VoidCallback onToggle,
  }) {
    return TextField(
      controller: controller,
      obscureText: obscure,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: const Icon(
          Icons.lock_outline,
          color: AppColors.brand500,
          size: 20,
        ),
        suffixIcon: IconButton(
          icon: Icon(
            obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
            color: AppColors.brand500,
            size: 20,
          ),
          onPressed: onToggle,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Colors.black26),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: AppColors.brand500, width: 1.5),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
      ),
    );
  }

  Widget _buildError(String message) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFFFEBEB),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFD30D2A).withOpacity(0.4)),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline, color: Color(0xFFD30D2A), size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(color: Color(0xFFD30D2A), fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}
