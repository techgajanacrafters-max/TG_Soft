import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tgsoft/screens/admin_screen.dart';
import 'package:tgsoft/services/admin_pin_service.dart';
import 'package:tgsoft/themeData/colors.dart';
import 'package:tgsoft/widgets/global_loading_animation.dart';

class AdminPinScreen extends StatefulWidget {
  const AdminPinScreen({super.key});

  @override
  State<AdminPinScreen> createState() => _AdminPinScreenState();
}

class _AdminPinScreenState extends State<AdminPinScreen> {
  final AdminPinService _pinService = AdminPinService();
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
  bool _migrationRequired = false;
  String? _errorMessage;

  Future<void> _onNumberPressed(String value) async {
    if (_enteredPin.length >= 4 || _isVerifying) return;

    setState(() {
      _enteredPin += value;
      _errorMessage = null;
    });

    if (_enteredPin.length == 4) {
      await _verifyPin();
    }
  }

  Future<void> _verifyPin() async {
    setState(() => _isVerifying = true);
    final pin = _enteredPin;
    try {
      final isValid = await _pinService.verifyPin(pin);
      if (!mounted) return;
      if (!isValid) {
        setState(() {
          _enteredPin = '';
          _errorMessage = 'Incorrect Admin PIN. Please try again.';
          _isVerifying = false;
        });
        return;
      }

      setState(() {
        _enteredPin = '';
        _errorMessage = null;
        _isVerifying = false;
      });
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const AdminScreen()),
      );
    } on AdminPinMigrationRequiredException catch (error) {
      if (!mounted) return;
      setState(() {
        _enteredPin = '';
        _errorMessage = error.toString();
        _migrationRequired = true;
        _isVerifying = false;
      });
    } on FirebaseException catch (error) {
      if (!mounted) return;
      setState(() {
        _enteredPin = '';
        _errorMessage = error.code == 'permission-denied'
            ? 'Firestore denied Admin PIN access. Check this owner account and its security rules.'
            : 'Unable to verify the Admin PIN (${error.code}). Check your connection and try again.';
        _isVerifying = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _enteredPin = '';
        _errorMessage =
            'Unable to verify the Admin PIN. Check your connection and try again.';
        _isVerifying = false;
      });
    }
  }

  Future<void> _showMigrationResetDialog() async {
    final currentUser = FirebaseAuth.instance.currentUser;
    if (currentUser == null || currentUser.email == null) {
      setState(() => _errorMessage = 'Owner account information is missing.');
      return;
    }

    final passwordController = TextEditingController();
    final newPinController = TextEditingController();
    final confirmPinController = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        var isSaving = false;
        String? dialogError;
        return StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text('Migrate Admin PIN'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Confirm your owner password and choose a new four-digit PIN.',
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: passwordController,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Current Owner Password',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: newPinController,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    maxLength: 4,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'New Admin PIN',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: confirmPinController,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    maxLength: 4,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Confirm New Admin PIN',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (dialogError != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      dialogError!,
                      style: const TextStyle(color: Colors.red),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSaving ? null : () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: isSaving
                    ? null
                    : () async {
                        final password = passwordController.text.trim();
                        final newPin = newPinController.text.trim();
                        final confirmPin = confirmPinController.text.trim();

                        if (password.isEmpty ||
                            !RegExp(r'^\d{4}$').hasMatch(newPin) ||
                            newPin != confirmPin) {
                          setDialogState(() {
                            dialogError =
                                'Enter the password and matching four-digit PINs.';
                          });
                          return;
                        }

                        if (password.length == 4 &&
                            RegExp(r'^\d{4}$').hasMatch(password)) {
                          setDialogState(() {
                            dialogError =
                                'You entered "$password", which is a 4-digit PIN.\n'
                                'Please enter your TGSoft account login password (at least 6 characters) used to sign into the app, NOT the Admin PIN.';
                          });
                          return;
                        }

                        setDialogState(() {
                          isSaving = true;
                          dialogError = null;
                        });
                        try {
                          final credential = EmailAuthProvider.credential(
                            email: currentUser.email!,
                            password: password,
                          );
                          await currentUser.reauthenticateWithCredential(
                            credential,
                          );
                          await _pinService.setPin(newPin);
                          if (!dialogContext.mounted) return;
                          Navigator.pop(dialogContext);
                          if (mounted) {
                            setState(() {
                              _migrationRequired = false;
                              _errorMessage =
                                  'PIN updated. Enter your new PIN to continue.';
                            });
                          }
                        } on FirebaseAuthException catch (e) {
                          setDialogState(() {
                            isSaving = false;
                            dialogError = _authErrorForReauth(e.code);
                          });
                        } on FirebaseException catch (error) {
                          setDialogState(() {
                            isSaving = false;
                            dialogError =
                                error.message ?? 'Unable to reset Admin PIN.';
                          });
                        } catch (error) {
                          setDialogState(() {
                            isSaving = false;
                            dialogError = 'Unable to reset Admin PIN: $error';
                          });
                        }
                      },
                child: isSaving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: GlobalLoadingAnimation(strokeWidth: 2),
                      )
                    : const Text('Reset PIN'),
              ),
            ],
          ),
        );
      },
    );
    passwordController.dispose();
    newPinController.dispose();
    confirmPinController.dispose();
  }

  static String _authErrorForReauth(String code) {
    switch (code) {
      case 'wrong-password':
      case 'invalid-credential':
        return 'The password you entered is incorrect.\n'
            'Please enter your TGSoft login password (used to log into the app), NOT the 4-digit Admin PIN.';
      case 'user-mismatch':
        return 'The credentials do not match the signed-in account.';
      case 'user-not-found':
        return 'No account found. Please sign in again.';
      case 'invalid-email':
        return 'The account email is invalid. Please sign in again.';
      case 'requires-recent-login':
        return 'Your session has expired. Please sign out and sign in again, '
            'then retry.';
      case 'too-many-requests':
        return 'Too many failed attempts. Please wait a moment and try again.';
      case 'network-request-failed':
        return 'Network error. Please check your connection and try again.';
      case 'operation-not-allowed':
        return 'Password sign-in is not enabled for this account.';
      default:
        return 'Authentication failed ($code). Please try again.';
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
      width: 18,
      height: 18,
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
        title: const Text('Admin PIN'),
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
                      width: 96,
                      height: 72,
                      fit: BoxFit.contain,
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Enter Admin PIN',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                        color: AppColors.brand700,
                      ),
                    ),
                    const SizedBox(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: List.generate(4, (index) {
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
                    if (_migrationRequired)
                      TextButton(
                        onPressed: _showMigrationResetDialog,
                        child: const Text('Reset with owner password'),
                      ),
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
