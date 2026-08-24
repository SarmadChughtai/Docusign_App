import 'dart:async';
import 'dart:ui' as ui;
import 'dart:typed_data';
import 'package:flutter/material.dart';

class BinarizedSignature {
  final ui.Image image;
  final Rect inkBoundingBox;
  BinarizedSignature({required this.image, required this.inkBoundingBox});
}

/// Adaptive Thresholding to separate ink from paper shadows cleanly.
Future<BinarizedSignature?> binarizeSignatureImage(Uint8List inputBytes) async {
  try {
    final Completer<ui.Image> completer = Completer();
    ui.decodeImageFromList(inputBytes, (img) => completer.complete(img));
    final ui.Image srcImage = await completer.future;

    final ByteData? byteData = await srcImage.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (byteData == null) return null;

    final Uint8List pixels = byteData.buffer.asUint8List();
    final width = srcImage.width;
    final height = srcImage.height;

    // Step 1: Compute Grayscale Luminance
    List<int> luminances = List.filled(pixels.length ~/ 4, 0);
    double sumLuminance = 0;

    for (int i = 0; i < pixels.length; i += 4) {
      final int r = pixels[i];
      final int g = pixels[i + 1];
      final int b = pixels[i + 2];

      // Standard relative luminance
      final int lum = (0.299 * r + 0.587 * g + 0.114 * b).round();
      final int idx = i ~/ 4;
      luminances[idx] = lum;
      sumLuminance += lum;
    }

    final double avgLum = sumLuminance / luminances.length;
    // Set dynamic threshold relative to overall image brightness
    final int dynamicThreshold = (avgLum * 0.72).clamp(40.0, 180.0).toInt();

    int minX = width, minY = height, maxX = 0, maxY = 0;
    bool foundInk = false;

    // Step 2: Apply Thresholding & Force Clean Black Ink on White Background
    for (int i = 0; i < pixels.length; i += 4) {
      final int idx = i ~/ 4;
      final int lum = luminances[idx];
      final int x = idx % width;
      final int y = idx ~/ width;

      // Darkest strokes are the signature ink
      if (lum < dynamicThreshold) {
        // FORCE SOLID BLACK INK
        pixels[i] = 0;       // Red
        pixels[i + 1] = 0;   // Green
        pixels[i + 2] = 0;   // Blue
        pixels[i + 3] = 255; // Alpha

        foundInk = true;
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
      } else {
        // FORCE PURE WHITE BACKGROUND
        pixels[i] = 255;     // Red
        pixels[i + 1] = 255; // Green
        pixels[i + 2] = 255; // Blue
        pixels[i + 3] = 255; // Alpha
      }
    }

    final Completer<ui.Image> outCompleter = Completer();
    ui.decodeImageFromPixels(
      pixels,
      width,
      height,
      ui.PixelFormat.rgba8888,
          (img) => outCompleter.complete(img),
    );
    final ui.Image binarizedImage = await outCompleter.future;

    const double pad = 12;
    final Rect box = foundInk
        ? Rect.fromLTRB(
      (minX - pad).clamp(0, width.toDouble()),
      (minY - pad).clamp(0, height.toDouble()),
      (maxX + pad).clamp(0, width.toDouble()),
      (maxY + pad).clamp(0, height.toDouble()),
    )
        : Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble());

    return BinarizedSignature(image: binarizedImage, inkBoundingBox: box);
  } catch (e) {
    debugPrint('Signature Threshold Error: $e');
    return null;
  }
}

class SignatureCropScreen extends StatefulWidget {
  final ui.Image sourceImage;
  final Rect initialCropRect;

  const SignatureCropScreen({
    super.key,
    required this.sourceImage,
    required this.initialCropRect,
  });

  @override
  State<SignatureCropScreen> createState() => _SignatureCropScreenState();
}

class _SignatureCropScreenState extends State<SignatureCropScreen> {
  static const double _maxDisplayWidth = 280;
  static const double _handleSize = 18;
  static const double _minCropSize = 20;

  late Rect _cropRectImageSpace;
  late double _scale;
  late Size _displaySize;

  @override
  void initState() {
    super.initState();
    _cropRectImageSpace = widget.initialCropRect;

    final imgW = widget.sourceImage.width.toDouble();
    final imgH = widget.sourceImage.height.toDouble();
    _scale = _maxDisplayWidth / imgW;
    _displaySize = Size(imgW * _scale, imgH * _scale);
  }

  Rect get _displayRect => Rect.fromLTRB(
    _cropRectImageSpace.left * _scale,
    _cropRectImageSpace.top * _scale,
    _cropRectImageSpace.right * _scale,
    _cropRectImageSpace.bottom * _scale,
  );

  void _updateFromDisplayRect(Rect r) {
    final clamped = Rect.fromLTRB(
      r.left.clamp(0, _displaySize.width),
      r.top.clamp(0, _displaySize.height),
      r.right.clamp(0, _displaySize.width),
      r.bottom.clamp(0, _displaySize.height),
    );
    if (clamped.width < _minCropSize || clamped.height < _minCropSize) return;
    setState(() {
      _cropRectImageSpace = Rect.fromLTRB(
        clamped.left / _scale,
        clamped.top / _scale,
        clamped.right / _scale,
        clamped.bottom / _scale,
      );
    });
  }

  void _reset() => setState(() => _cropRectImageSpace = widget.initialCropRect);

  Future<void> _apply() async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);

    final src = _cropRectImageSpace;
    final dst = Rect.fromLTWH(0, 0, src.width, src.height);

    // White background fill
    canvas.drawRect(dst, Paint()..color = Colors.white);
    // Draw signature
    canvas.drawImageRect(widget.sourceImage, src, dst, Paint());

    final picture = recorder.endRecording();
    final croppedImage = await picture.toImage(src.width.round(), src.height.round());
    final byteData = await croppedImage.toByteData(format: ui.ImageByteFormat.png);

    if (!mounted) return;
    if (byteData != null) {
      Navigator.of(context).pop(byteData.buffer.asUint8List());
    } else {
      Navigator.of(context).pop(null);
    }
  }

  Widget _handle(Rect r, Alignment alignment, Rect Function(Offset delta) resize) {
    return Positioned(
      left: alignment.x < 0 ? r.left - _handleSize / 2 : null,
      right: alignment.x > 0 ? _displaySize.width - r.right - _handleSize / 2 : null,
      top: alignment.y < 0 ? r.top - _handleSize / 2 : null,
      bottom: alignment.y > 0 ? _displaySize.height - r.bottom - _handleSize / 2 : null,
      child: GestureDetector(
        onPanUpdate: (d) => _updateFromDisplayRect(resize(d.delta)),
        child: Container(
          width: _handleSize,
          height: _handleSize,
          decoration: BoxDecoration(
            color: const Color(0xFF007BFF),
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 2),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = _displayRect;

    return Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      insetPadding: const EdgeInsets.all(20),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Adjust your signature',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Color(0xFF1E293B)),
            ),
            const SizedBox(height: 4),
            const Text(
              'Drag the corner dots to crop tightly around the ink.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: Colors.grey),
            ),
            const SizedBox(height: 14),
            Container(
              width: _displaySize.width,
              height: _displaySize.height,
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(color: const Color(0xFFCBD5E1)),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: RawImage(
                      image: widget.sourceImage,
                      width: _displaySize.width,
                      height: _displaySize.height,
                      fit: BoxFit.fill,
                    ),
                  ),
                  Positioned(
                    left: r.left,
                    top: r.top,
                    width: r.width,
                    height: r.height,
                    child: GestureDetector(
                      onPanUpdate: (d) => _updateFromDisplayRect(r.shift(d.delta)),
                      child: Container(
                        decoration: BoxDecoration(
                          color: const Color(0xFF007BFF).withOpacity(0.12),
                          border: Border.all(color: const Color(0xFF007BFF), width: 1.5),
                        ),
                      ),
                    ),
                  ),
                  _handle(r, Alignment.topLeft,
                          (d) => Rect.fromLTRB(r.left + d.dx, r.top + d.dy, r.right, r.bottom)),
                  _handle(r, Alignment.topRight,
                          (d) => Rect.fromLTRB(r.left, r.top + d.dy, r.right + d.dx, r.bottom)),
                  _handle(r, Alignment.bottomLeft,
                          (d) => Rect.fromLTRB(r.left + d.dx, r.top, r.right, r.bottom + d.dy)),
                  _handle(r, Alignment.bottomRight,
                          (d) => Rect.fromLTRB(r.left, r.top, r.right + d.dx, r.bottom + d.dy)),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(null),
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: 4),
                OutlinedButton(onPressed: _reset, child: const Text('Reset')),
                const SizedBox(width: 8),
                ElevatedButton(
                  onPressed: _apply,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF007BFF),
                    foregroundColor: Colors.white,
                  ),
                  child: const Text('Apply'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}