import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:pdfx/pdfx.dart';

/// Renders every page of a PDF, stacked vertically, one under the
/// other — matches how the web version's pdf.js loop draws one
/// <canvas> per page instead of just the first page.
///
/// Shared between the canvas/creator screen and the document preview
/// screen so both show the full, multi-page document.
class PdfMultiPagePreview extends StatefulWidget {
  final Uint8List bytes;
  final double width;
  const PdfMultiPagePreview({super.key, required this.bytes, required this.width});

  @override
  State<PdfMultiPagePreview> createState() => _PdfMultiPagePreviewState();
}

class _PdfMultiPagePreviewState extends State<PdfMultiPagePreview> {
  List<Uint8List> _renderedPages = [];
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _renderAllPages();
  }

  @override
  void didUpdateWidget(covariant PdfMultiPagePreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.bytes, widget.bytes)) {
      _renderAllPages();
    }
  }

  Future<void> _renderAllPages() async {
    setState(() {
      _isLoading = true;
      _error = null;
      _renderedPages = [];
    });

    PdfDocument? document;
    try {
      document = await PdfDocument.openData(widget.bytes);
      final pages = <Uint8List>[];

      for (int i = 1; i <= document.pagesCount; i++) {
        final page = await document.getPage(i);
        try {
          final rendered = await page.render(
            width: page.width * 2,
            height: page.height * 2,
            format: PdfPageImageFormat.png,
          );
          if (rendered?.bytes != null) pages.add(rendered!.bytes);
        } finally {
          await page.close();
        }
      }

      if (!mounted) return;
      setState(() {
        _renderedPages = pages;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'PDF preview cant be load but Document can be use for signing .';
        _isLoading = false;
      });
    } finally {
      await document?.close();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const SizedBox(
        height: 300,
        child: Center(child: CircularProgressIndicator(color: Colors.white)),
      );
    }
    if (_error != null || _renderedPages.isEmpty) {
      return SizedBox(
        height: 300,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(
              _error ?? 'PDF preview is available.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
          ),
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (int i = 0; i < _renderedPages.length; i++) ...[
          if (i > 0) Container(height: 10, color: const Color(0xFF6C757D)),
          Image.memory(_renderedPages[i], fit: BoxFit.fitWidth, width: widget.width),
        ],
      ],
    );
  }
}