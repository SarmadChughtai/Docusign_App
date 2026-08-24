import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:docu_sign/services/api_services.dart';
import 'package:docu_sign/screen/signature_crop_screen.dart';
import 'package:docu_sign/screen/dashboard_screen.dart';

class CompleteSignatureScreen extends StatefulWidget {
  final int userId;
  final String name;

  const CompleteSignatureScreen({
    super.key,
    required this.userId,
    required this.name,
  });

  @override
  State<CompleteSignatureScreen> createState() => _CompleteSignatureScreenState();
}

class _CompleteSignatureScreenState extends State<CompleteSignatureScreen> {
  static const blue = Color(0xFF2563EB);
  static const navy = Color(0xFF1E293B);
  static const grey = Color(0xFF64748B);
  static const border = Color(0xFFE2E8F0);

  Uint8List? _finalSignatureBytes;
  String? _pickedFileName;
  bool _isPicking = false;
  bool _isSaving = false;
  String? _errorText;

  Future<void> _pickAndProcessSignature() async {
    if (_isPicking) return;
    setState(() {
      _isPicking = true;
      _errorText = null;
    });

    try {
      // Direct call for file_picker v11+
      final result = await FilePicker.pickFiles(
        type: FileType.image,
        withData: true,
      );

      if (result == null || result.files.isEmpty) {
        setState(() => _isPicking = false);
        return;
      }

      final picked = result.files.single;
      final bytes = picked.bytes;

      if (bytes == null) {
        setState(() {
          _isPicking = false;
          _errorText = 'Could not read that image. Please try a different file.';
        });
        return;
      }

      final binarized = await binarizeSignatureImage(bytes);
      if (binarized == null) {
        setState(() {
          _isPicking = false;
          _errorText = 'Could not process that image. Please try a different file.';
        });
        return;
      }

      if (!mounted) return;
      final croppedBytes = await showDialog<Uint8List?>(
        context: context,
        barrierDismissible: false,
        builder: (_) => SignatureCropScreen(
          sourceImage: binarized.image,
          initialCropRect: binarized.inkBoundingBox,
        ),
      );

      setState(() {
        _isPicking = false;
        if (croppedBytes != null) {
          _finalSignatureBytes = croppedBytes;
          _pickedFileName = picked.name;
        }
      });
    } catch (e) {
      setState(() {
        _isPicking = false;
        _errorText = 'Something went wrong reading that image. Please try again.';
      });
    }
  }

  Future<void> _saveAndContinue() async {
    if (_finalSignatureBytes == null) {
      setState(() => _errorText = 'Please upload and adjust your signature first.');
      return;
    }

    setState(() {
      _isSaving = true;
      _errorText = null;
    });

    final rawBase64 = base64Encode(_finalSignatureBytes!).replaceAll('\n', '').replaceAll('\r', '');
    final base64Image = 'data:image/png;base64,$rawBase64';

    final result = await ApiService.saveProfile(
      userId: widget.userId,
      name: widget.name,
      signatureBase64: base64Image,
    );

    if (!mounted) return;
    setState(() => _isSaving = false);

    if (result["success"] != true) {
      setState(() {
        _errorText = result["message"] ?? 'Failed to save your signature. Please try again.';
      });
      return;
    }

    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (context) => const DashboardScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final firstName = widget.name.trim().isNotEmpty ? widget.name.trim().split(' ').first : 'there';

    return PopScope(
      canPop: false,
      child: Scaffold(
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
                  BoxShadow(color: Colors.black.withOpacity(0.06), blurRadius: 20),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Almost Done, $firstName!',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 20, color: navy),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Since you signed up with Google, we still need a reference signature on file before you can sign or send documents.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: grey, fontSize: 13),
                  ),
                  const SizedBox(height: 24),
                  if (_finalSignatureBytes != null)
                    Container(
                      margin: const EdgeInsets.only(bottom: 16),
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        border: Border.all(color: border),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Image.memory(
                        _finalSignatureBytes!,
                        height: 90,
                        fit: BoxFit.contain,
                      ),
                    ),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: OutlinedButton(
                      onPressed: _isPicking ? null : _pickAndProcessSignature,
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: border),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                      child: _isPicking
                          ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2, color: navy),
                      )
                          : Text(
                        _finalSignatureBytes != null
                            ? (_pickedFileName ?? 'Signature selected')
                            : 'Upload Your Signature',
                        style: const TextStyle(color: navy),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  if (_errorText != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _errorText!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.red, fontSize: 13),
                    ),
                  ],
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton(
                      onPressed: _isSaving ? null : _saveAndContinue,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: blue,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                      child: _isSaving
                          ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                      )
                          : const Text(
                        'Save Signature & Continue',
                        style: TextStyle(color: Colors.white, fontSize: 16),
                      ),
                    ),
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