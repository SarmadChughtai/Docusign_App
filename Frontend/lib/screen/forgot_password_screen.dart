import 'package:flutter/material.dart';
import 'package:docu_sign/services/api_services.dart';

class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key});
  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final email = TextEditingController();
  bool isLoading = false;
  bool emailSent = false;
  String? errorText;

  static const blue = Color(0xFF2563EB);
  static const navy = Color(0xFF1E293B);
  static const grey = Color(0xFF64748B);
  static const border = Color(0xFFE2E8F0);

  InputDecoration deco(String hint) => InputDecoration(
    hintText: hint,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: const BorderSide(color: border),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: const BorderSide(color: blue),
    ),
  );

  bool _isValidEmail(String value) {
    return RegExp(r'^[\w\.\-]+@([\w\-]+\.)+[\w\-]{2,4}$').hasMatch(value);
  }

  Future<void> handleSendResetLink() async {
    final trimmed = email.text.trim();

    if (trimmed.isEmpty || !_isValidEmail(trimmed)) {
      setState(() => errorText = "Please enter a valid email address");
      return;
    }

    setState(() {
      errorText = null;
      isLoading = true;
    });

    final result = await ApiService.forgotPassword(trimmed);

    if (!mounted) return;

    setState(() {
      isLoading = false;

      if (result["success"] == true) {
        emailSent = true;
      } else {
        errorText = result["message"] ?? "Something went wrong. Please try again.";
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF1F5F9),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Container(
            width: 380,
            padding: const EdgeInsets.all(32),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.06),
                  blurRadius: 20,
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                RichText(
                  text: const TextSpan(
                    children: [
                      TextSpan(
                        text: 'Doc',
                        style: TextStyle(
                          color: navy,
                          fontSize: 26,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      TextSpan(
                        text: 'Signer',
                        style: TextStyle(
                          color: blue,
                          fontSize: 26,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                if (!emailSent) ...[
                  Icon(Icons.lock_reset, color: blue, size: 40),
                  const SizedBox(height: 12),
                  const Text(
                    'Forgot your password?',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: navy),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Enter your registered email and we will send you a link to reset your password.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: grey, fontSize: 14),
                  ),
                  const SizedBox(height: 24),
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Email Address',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: email,
                    keyboardType: TextInputType.emailAddress,
                    decoration: deco('Enter your registered email'),
                  ),

                  if (errorText != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      errorText!,
                      style: const TextStyle(color: Colors.red, fontSize: 13),
                    ),
                  ],

                  const SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton(
                      onPressed: isLoading ? null : handleSendResetLink,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: blue,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      child: isLoading
                          ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2,
                        ),
                      )
                          : const Text(
                        'Send Reset Link',
                        style: TextStyle(color: Colors.white, fontSize: 16),
                      ),
                    ),
                  ),
                ] else ...[
                  Icon(Icons.mark_email_read_outlined, color: const Color(0xFF16A34A), size: 44),
                  const SizedBox(height: 12),
                  const Text(
                    'Check your inbox',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: navy),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'If ${email.text.trim()} is registered with us, a password reset link has been sent. The link will expire in 30 minutes.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: grey, fontSize: 14),
                  ),
                  const SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: OutlinedButton(
                      onPressed: () => setState(() => emailSent = false),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: border),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      child: const Text(
                        'Use a different email',
                        style: TextStyle(color: navy),
                      ),
                    ),
                  ),
                ],

                const SizedBox(height: 20),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text(
                    "Back to Sign In",
                    style: TextStyle(color: blue, fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}