import 'package:animated_text_kit/animated_text_kit.dart';
import 'package:flutter/material.dart';
import 'package:tgsoft/themeData/colors.dart';

import '../fragments/glass_morphic_container.dart';
import '../services/admin_pin_service.dart';
import 'package:tgsoft/widgets/global_loading_animation.dart';
import '../widgets/tgsoft_watermark.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final AdminPinService _pinService = AdminPinService();

  int _failedAttempts = 0;
  bool _isLocked = false;
  String enteredPin = "";
  bool isError = false;
  bool isLoading = false;
  String _errorMessage = 'Incorrect Admin PIN. Try again.';

  @override
  void initState() {
    super.initState();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _clearPin();
    });
  }

  @override
  void dispose() {
    enteredPin = "";
    isError = false;
    _errorMessage = 'Incorrect Admin PIN. Try again.';
    isLoading = false;
    super.dispose();
  }

  void _clearPin() {
    if (mounted) {
      setState(() {
        enteredPin = "";
        isError = false;
        isLoading = false;
      });
    }
  }

  void _onNumberPressed(String number) {
    if (enteredPin.length < 4) {
      setState(() {
        enteredPin += number;
        isError = false;
      });

      if (enteredPin.length == 4) {
        _verifyPin();
      }
    }
  }

  void _onDeletePressed() {
    if (enteredPin.isNotEmpty) {
      setState(() {
        enteredPin = enteredPin.substring(0, enteredPin.length - 1);
        isError = false;
        _errorMessage = 'Incorrect Admin PIN. Try again.';
      });
    }
  }

  Future<void> _verifyPin() async {
    if (_isLocked) return;

    setState(() {
      isLoading = true;
    });

    final pin = enteredPin;
    try {
      final isValid = await _pinService.verifyPin(pin);
      if (!mounted) return;
      if (isValid) {
        setState(() {
          isLoading = false;
          enteredPin = "";
          isError = false;
          _failedAttempts = 0;
        });
        Navigator.pushReplacementNamed(context, '/admin');
        return;
      }

      _failedAttempts++;
      setState(() {
        isLoading = false;
        isError = true;
        _errorMessage = 'Incorrect Admin PIN. Try again.';
        enteredPin = "";
      });
      if (_failedAttempts >= 5) {
        _lockTemporarily();
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        isLoading = false;
        isError = true;
        _errorMessage =
            'Unable to verify the Admin PIN. Check your connection and try again.';
        enteredPin = "";
      });
    }
  }

  void _lockTemporarily() {
    setState(() {
      _isLocked = true;
    });

    Future.delayed(const Duration(seconds: 30), () {
      if (!mounted) return;
      setState(() {
        _isLocked = false;
        _failedAttempts = 0;
      });
    });
  }

  Widget _buildNumberButton(String number) {
    return GestureDetector(
      onTap: isLoading || _isLocked ? null : () => _onNumberPressed(number),
      child: GlassmorphicContainer(
        bordercolor: Colors.white,
        color: Colors.transparent,
        child: Center(
          child: Text(
            number,
            style: const TextStyle(
              fontSize: 32,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [
              AppColors.brand400,
              AppColors.brand500,
              AppColors.brand600,
              AppColors.brand700,
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: Stack(
          children: [
            const TgSoftWatermark(size: 320, opacity: 0.045),
            SafeArea(
              child: Column(
                children: [
                  Image.asset(
                    'assets/logo/tg logo.jpeg',
                    height: 200,
                    width: 200,
                    fit: BoxFit.contain,
                  ),
              // Header
              Expanded(
                flex: 0,
                child: Container(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      AnimatedTextKit(
                        animatedTexts: [
                          TypewriterAnimatedText(
                            'ADMIN LOGIN',
                            textStyle: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                              letterSpacing: 2,
                            ),
                            speed: const Duration(milliseconds: 100),
                          ),
                        ],
                        totalRepeatCount: 1,
                      ),
                    ],
                  ),
                ),
              ),
              // PIN Display
              Expanded(
                flex: 0,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    GlassmorphicContainer(
                      color: Colors.transparent,
                      bordercolor: Colors.transparent,
                      width: 250,
                      height: 50,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: List.generate(4, (index) {
                          return Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 15),
                            child: Container(
                              width: 20,
                              height: 20,
                              decoration: BoxDecoration(
                                border: Border.all(
                                  width: 2,
                                  color: Colors.white,
                                ),
                                shape: BoxShape.circle,
                                color: index < enteredPin.length
                                    ? Colors.white
                                    : Colors.transparent,
                                boxShadow: index < enteredPin.length
                                    ? [
                                        BoxShadow(
                                          color: Colors.white.withValues(
                                            alpha: 0.8,
                                          ),
                                        ),
                                      ]
                                    : [],
                              ),
                            ),
                          );
                        }),
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (isError)
                      Text(
                        _errorMessage,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),

                    if (_isLocked)
                      const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: Text(
                          "Too many attempts. Try again later.",
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),

                    if (isLoading)
                      const SizedBox(
                        height: 50,
                        child: Center(
                          child: GlobalLoadingAnimation(
                            color: Colors.white,
                            strokeWidth: 2,
                          ),
                        ),
                      ),
                  ],
                ),
              ),

              // Number Pad
              Expanded(
                flex: 3,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(65, 15, 65, 0),
                  child: GridView.count(
                    crossAxisCount: 3,
                    mainAxisSpacing: 15,
                    crossAxisSpacing: 15,
                    childAspectRatio: 1.0,
                    children: [
                      _buildNumberButton("1"),
                      _buildNumberButton("2"),
                      _buildNumberButton("3"),
                      _buildNumberButton("4"),
                      _buildNumberButton("5"),
                      _buildNumberButton("6"),
                      _buildNumberButton("7"),
                      _buildNumberButton("8"),
                      _buildNumberButton("9"),
                      Container(),
                      _buildNumberButton("0"),
                      GestureDetector(
                        onTap: _onDeletePressed,
                        child: GlassmorphicContainer(
                          height: 50,
                          width: 50,
                          bordercolor: Colors.white,
                          color: Colors.transparent,
                          child: const Center(
                            child: Icon(
                              Icons.backspace,
                              color: Colors.white,
                              size: 28,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
          ],
        ),
      ),
    );
  }
}
