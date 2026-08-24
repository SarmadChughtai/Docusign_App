import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:docu_sign/services/api_services.dart';
import 'package:docu_sign/screen/dashboard_screen.dart';
import 'package:docu_sign/screen/complete_signature_screen.dart';

class SignupScreen extends StatefulWidget {
  const SignupScreen({super.key});
  @override
  State<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends State<SignupScreen> {
  final name = TextEditingController();
  final email = TextEditingController();
  final pass = TextEditingController();

  bool hidePass = true;
  bool isLoading = false;
  bool isGoogleLoading = false;

  String? errorText;

  final ImagePicker picker = ImagePicker();
  XFile? signatureFile;

  final GoogleSignIn googleSignIn = GoogleSignIn(
    serverClientId:
    "459129558296-m5nd8bn5vrahoau7v1ptao16oieffmq9.apps.googleusercontent.com",
  );

  Future<void> pickSignature() async {
    final picked = await picker.pickImage(source: ImageSource.gallery);
    if (picked != null) {
      setState(
            () => signatureFile = picked,
      );
    }
  }

  static const blue = Color(0xFF2563EB);
  static const navy = Color(0xFF1E293B);
  static const grey = Color(0xFF64748B);
  static const border = Color(0xFFE2E8F0);

  InputDecoration deco(String hint, {Widget? suffix}) => InputDecoration(
    hintText: hint,
    suffixIcon: suffix,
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

  Future<void> handleSignup() async {
    if (name.text.isEmpty || email.text.isEmpty || pass.text.isEmpty) {
      setState(() => errorText = "All fields are required");
      return;
    }
    setState(() {
      errorText = null;
      isLoading = true;
    });

    final result = await ApiService.signup(
      name.text.trim(),
      email.text.trim(),
      pass.text.trim(),
    );

    if (result["success"] != true) {
      setState(() {
        isLoading = false;
        errorText = result["message"];
      });
      return;
    }

    final int userId = result["userId"];

    String? signatureBase64;
    if (signatureFile != null) {
      final bytes = await File(signatureFile!.path).readAsBytes();
      signatureBase64 = base64Encode(bytes);

      await ApiService.saveProfile(
        userId: userId,
        name: name.text.trim(),
        signatureBase64: signatureBase64,
      );
    }

    setState(() => isLoading = false);

    if (!mounted) return;

    if (signatureBase64 != null) {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (context) => const DashboardScreen()),
      );
    } else {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (context) => CompleteSignatureScreen(
            userId: userId,
            name: name.text.trim(),
          ),
        ),
      );
    }
  }

  Future<void> handleGoogleSignIn() async {
    setState(() {
      errorText = null;
      isGoogleLoading = true;
    });

    try {
      await googleSignIn.signOut();
      final account = await googleSignIn.signIn();

      if (account == null) {
        setState(() => isGoogleLoading = false);
        return;
      }

      final auth = await account.authentication.timeout(
        const Duration(seconds: 15),
        onTimeout: () => throw Exception('Google authentication timed out'),
      );
      final idToken = auth.idToken;

      if (idToken == null) {
        setState(() => isGoogleLoading = false);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Couldn't get a token from Google, please try again")),
        );
        return;
      }

      final result = await ApiService.googleLogin(idToken).timeout(
        const Duration(seconds: 20),
        onTimeout: () => {"success": false, "message": "No response from server, please try again"},
      );

      setState(() => isGoogleLoading = false);
      if (!mounted) return;

      if (result["success"] != true) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(result["message"] ?? "Google Login failed")),
        );
        return;
      }

      final data = result["data"] as Map<String, dynamic>?;
      final int? userId = data?["userId"] as int?;
      final String accountName =
      (data?["name"] as String?)?.trim().isNotEmpty == true
          ? data!["name"] as String
          : name.text.trim();

      final bool hasSignature = data?["hasSignature"] == true ||
          data?["hasDefaultSignature"] == true ||
          (data?["signature"] != null && data!["signature"].toString().isNotEmpty);

      if (userId == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Invalid User ID returned")),
        );
        return;
      }

      if (hasSignature) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (context) => const DashboardScreen()),
        );
      } else {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (context) => CompleteSignatureScreen(userId: userId, name: accountName),
          ),
        );
      }
    } catch (e) {
      setState(() => isGoogleLoading = false);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Google sign-in error: $e")),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool anyLoading = isLoading || isGoogleLoading;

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
                Text(
                  'Create your account to start signing documents',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: grey, fontSize: 14),
                ),
                const SizedBox(height: 24),

                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Full Name',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: name,
                  decoration: deco('Enter your full name'),
                ),
                const SizedBox(height: 16),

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
                  decoration: deco('Enter your email'),
                ),
                const SizedBox(height: 16),

                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Password',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: pass,
                  obscureText: hidePass,
                  decoration: deco(
                    'Create a password',
                    suffix: IconButton(
                      icon: Icon(
                        hidePass
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                      onPressed: () => setState(() => hidePass = !hidePass),
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Upload Default Signature',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    OutlinedButton(
                      onPressed: pickSignature,
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: border),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      child: const Text(
                        'Choose File',
                        style: TextStyle(color: navy),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        signatureFile != null
                            ? signatureFile!.name
                            : 'No file chosen',
                        style: TextStyle(color: grey, fontSize: 13),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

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
                    onPressed: anyLoading ? null : handleSignup,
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
                      'Sign Up',
                      style: TextStyle(color: Colors.white, fontSize: 16),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    const Expanded(child: Divider()),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Text('OR', style: TextStyle(color: grey)),
                    ),
                    const Expanded(child: Divider()),
                  ],
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: OutlinedButton.icon(
                    onPressed: anyLoading ? null : handleGoogleSignIn,
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: border),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    icon: isGoogleLoading
                        ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: navy,
                      ),
                    )
                        : const Icon(
                      Icons.g_mobiledata,
                      color: Colors.red,
                      size: 24,
                    ),
                    label: Text(
                      isGoogleLoading ? 'Signing in...' : 'Continue with Google',
                      style: const TextStyle(color: navy),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text(
                    "Already have an account? Sign In",
                    style: TextStyle(color: blue, fontSize: 12),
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