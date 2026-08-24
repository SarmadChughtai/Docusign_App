import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:docu_sign/screen/signature_crop_screen.dart';
import 'package:docu_sign/screen/pdf_multi_page_preview_screen.dart';
import 'package:printing/printing.dart';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:open_file/open_file.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:docu_sign/services/api_services.dart';

import 'package:pdf/pdf.dart' as pdf_lib;
import 'package:pdf/widgets.dart' as pw;

enum CanvasMode { creator, signer }

class CanvasWorkflowScreen extends StatefulWidget {
  final CanvasMode mode;
  final bool isSelfSign;
  final String activeUserName;
  final String activeUserEmail;
  final int? documentId;

  const CanvasWorkflowScreen({
    super.key,
    required this.mode,
    this.isSelfSign = false,
    this.activeUserName = '',
    this.activeUserEmail = '',
    this.documentId,
  });

  @override
  State<CanvasWorkflowScreen> createState() => _CanvasWorkflowScreenState();
}

class _CanvasWorkflowScreenState extends State<CanvasWorkflowScreen> {
  PlatformFile? _importedFile;
  bool get _hasDocumentImported => _importedFile != null;

  DateTime? _selectedDeadline;
  String? _selectedShape;
  bool _isPicking = false;

  int? _senderId;
  bool _isSubmitting = false;
  List<_PlacedField> _placedFields = [];
  double? _canvasWidth;

  @override
  void initState() {
    super.initState();
    _loadSenderId();
  }

  Future<void> _loadSenderId() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() => _senderId = prefs.getInt('userId'));
  }

  void _onFieldsChanged(List<_PlacedField> fields) {
    setState(() => _placedFields = fields);
  }

  void _onCanvasWidthChanged(double width) {
    _canvasWidth = width;
  }

  String _mimeTypeForExtension(String? extension) {
    switch ((extension ?? '').toLowerCase()) {
      case 'pdf':
        return 'application/pdf';
      case 'doc':
        return 'application/msword';
      case 'docx':
        return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
      default:
        return 'application/octet-stream';
    }
  }

  Future<void> _finalizeAndSend() async {
    if (_importedFile == null) {
      _showToast('Please upload a document first.');
      return;
    }
    if (_placedFields.isEmpty) {
      _showToast('Please tap on the document to place at least one signature slot.');
      return;
    }

    if (!widget.isSelfSign) {
      final unassigned = _placedFields.where((f) => f.assignedEmail == null || f.assignedEmail!.isEmpty);
      if (unassigned.isNotEmpty) {
        _showToast('Please tap on unassigned boxes to set signer emails.');
        return;
      }
      if (_selectedDeadline == null) {
        _showToast('Please select a workflow completion deadline.');
        return;
      }
    }

    setState(() => _isSubmitting = true);

    final boxesJson = jsonEncode(_placedFields.map((f) => {
      "id": f.hashCode.toString(),
      "shape": f.shape,
      "left": f.rect.left,
      "top": f.rect.top,
      "width": f.rect.width,
      "height": f.rect.height,
      "assignedEmail": widget.isSelfSign ? widget.activeUserEmail.trim().toLowerCase() : f.assignedEmail?.trim().toLowerCase(),
      "canvasWidth": _canvasWidth,
    }).toList());

    final deadline = _selectedDeadline ?? DateTime.now().add(const Duration(days: 30));
    final deadlineStr = '${deadline.year.toString().padLeft(4, '0')}-'
        '${deadline.month.toString().padLeft(2, '0')}-'
        '${deadline.day.toString().padLeft(2, '0')}';

    final fileBytes = _importedFile!.bytes;
    final String? pdfFileBase64 = fileBytes != null
        ? 'data:${_mimeTypeForExtension(_importedFile!.extension)};base64,${base64Encode(fileBytes)}'
        : null;

    final saveResult = await ApiService.saveWorkflow(
      name: _importedFile!.name,
      deadline: deadlineStr,
      status: widget.isSelfSign ? 'Action Required' : 'Waiting for others',
      boxesJson: boxesJson,
      senderId: _senderId ?? 0,
      pdfFileBase64: pdfFileBase64,
    );

    if (!mounted) return;

    if (saveResult["success"] != true) {
      setState(() => _isSubmitting = false);
      _showToast(saveResult["message"] ?? 'Failed to save workflow');
      return;
    }

    final documentId = saveResult["documentId"] as int;
    final emails = widget.isSelfSign
        ? [widget.activeUserEmail.trim().toLowerCase()]
        : _placedFields.map((f) => f.assignedEmail!.trim().toLowerCase()).toSet().toList();

    final assignResult = await ApiService.assignUsers(documentId, emails);

    setState(() => _isSubmitting = false);
    if (!mounted) return;

    if (assignResult["success"] == true) {
      if (widget.isSelfSign) {
        _showToast('Document saved! Opening for signature...');
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (context) => CanvasWorkflowScreen(
              mode: CanvasMode.signer,
              isSelfSign: true,
              activeUserName: widget.activeUserName,
              activeUserEmail: widget.activeUserEmail,
              documentId: documentId,
            ),
          ),
        );
      } else {
        _showToast('Workflow sent successfully for signatures!');
        Navigator.of(context).maybePop();
      }
    } else {
      _showToast(assignResult["message"] ?? 'Saved, but failed to assign signers.');
    }
  }

  void _showToast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _pickDocument() async {
    if (_isPicking) return;
    setState(() => _isPicking = true);
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf', 'doc', 'docx'],
        withData: true,
      );
      if (result != null && result.files.isNotEmpty) {
        setState(() => _importedFile = result.files.single);
      }
    } catch (e) {
      if (mounted) _showToast('File selection failed: $e');
    } finally {
      if (mounted) setState(() => _isPicking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isAssignedDocFlow = widget.mode == CanvasMode.signer && widget.documentId != null;

    return Scaffold(
      backgroundColor: const Color(0xFFF1F5F9),
      appBar: AppBar(
        title: Text(widget.isSelfSign
            ? 'Self Sign Document'
            : (widget.mode == CanvasMode.creator ? 'Create Signature Request' : 'Sign Workspace')),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF1E293B),
        elevation: 0.5,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ),
      body: isAssignedDocFlow
          ? (_senderId == null
          ? const Center(child: CircularProgressIndicator())
          : _AssignedDocumentSignerView(
        documentId: widget.documentId!,
        currentUserId: _senderId!,
        currentUserEmail: widget.activeUserEmail,
        currentUserName: widget.activeUserName,
        isSelfSign: widget.isSelfSign,
      ))
          : Column(
        children: [
          _CreatorWorkflowGuide(
            hasDocument: _hasDocumentImported,
            fieldsCount: _placedFields.length,
            hasDeadline: _selectedDeadline != null,
            selectedShape: _selectedShape,
            isSelfSign: widget.isSelfSign,
          ),

          if (widget.mode == CanvasMode.creator && _hasDocumentImported)
            _VisibleDrawingToolbar(
              selectedShape: _selectedShape,
              isSelfSign: widget.isSelfSign,
              onShapeSelected: (shape) {
                setState(() {
                  _selectedShape = (_selectedShape == shape) ? null : shape;
                });
              },
              selectedDeadline: _selectedDeadline,
              onPickDeadline: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: DateTime.now().add(const Duration(days: 1)),
                  firstDate: DateTime.now(),
                  lastDate: DateTime.now().add(const Duration(days: 365)),
                );
                if (picked != null) {
                  setState(() => _selectedDeadline = picked);
                }
              },
            ),

          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: _CanvasArea(
                mode: widget.mode,
                isSelfSign: widget.isSelfSign,
                activeUserEmail: widget.activeUserEmail,
                hasDocument: _hasDocumentImported,
                file: _importedFile,
                isPicking: _isPicking,
                onImportPressed: _pickDocument,
                selectedShape: _selectedShape,
                onShapeConsumed: () => setState(() => _selectedShape = null),
                onFieldsChanged: _onFieldsChanged,
                onCanvasWidthChanged: _onCanvasWidthChanged,
              ),
            ),
          ),

          if (widget.mode == CanvasMode.creator && _hasDocumentImported)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
              ),
              child: Row(
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${_placedFields.length} Slots Placed',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF1E293B)),
                      ),
                      if (!widget.isSelfSign)
                        Text(
                          _selectedDeadline == null
                              ? 'Deadline: Not Set'
                              : 'Due: ${_selectedDeadline!.day}/${_selectedDeadline!.month}/${_selectedDeadline!.year}',
                          style: TextStyle(
                            fontSize: 11,
                            color: _selectedDeadline == null ? const Color(0xFFDC2626) : const Color(0xFF16A34A),
                            fontWeight: FontWeight.w600,
                          ),
                        )
                      else
                        const Text(
                          'Auto-Assigned to You',
                          style: TextStyle(fontSize: 11, color: Color(0xFF16A34A), fontWeight: FontWeight.w600),
                        ),
                    ],
                  ),
                  const Spacer(),
                  ElevatedButton.icon(
                    onPressed: _isSubmitting ? null : _finalizeAndSend,
                    icon: _isSubmitting
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : Icon(widget.isSelfSign ? Icons.draw : Icons.send_rounded, size: 18),
                    label: Text(_isSubmitting
                        ? 'Saving...'
                        : (widget.isSelfSign ? 'PROCEED TO SIGN' : 'FINALIZE & SEND')),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF2563EB),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      elevation: 0,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _CreatorWorkflowGuide extends StatelessWidget {
  final bool hasDocument;
  final int fieldsCount;
  final bool hasDeadline;
  final String? selectedShape;
  final bool isSelfSign;

  const _CreatorWorkflowGuide({
    required this.hasDocument,
    required this.fieldsCount,
    required this.hasDeadline,
    required this.selectedShape,
    required this.isSelfSign,
  });

  @override
  Widget build(BuildContext context) {
    String stepTitle = 'STEP 1: Upload Document';
    String stepInstruction = 'Select a PDF or Word file from your phone to start.';
    Color badgeColor = const Color(0xFF2563EB);

    if (!hasDocument) {
      stepTitle = 'STEP 1: Upload Document';
      stepInstruction = 'Tap "Select PDF/Word File" button below.';
    } else if (selectedShape != null) {
      stepTitle = 'TAP TO PLACE SLOT ($selectedShape)';
      stepInstruction = 'Simply TAP anywhere on the document to drop signature slot!';
      badgeColor = const Color(0xFF16A34A);
    } else if (fieldsCount == 0) {
      stepTitle = 'STEP 2: Choose Tool & Tap Document';
      stepInstruction = 'Select "Rectangle" above, then TAP on the document to place slot.';
      badgeColor = const Color(0xFFCA8A04);
    } else if (isSelfSign) {
      stepTitle = 'SLOT PLACED!';
      stepInstruction = 'Tap "PROCEED TO SIGN" below to add your signature now.';
      badgeColor = const Color(0xFF16A34A);
    } else if (!hasDeadline) {
      stepTitle = 'STEP 3: Set Deadline';
      stepInstruction = 'Tap "Set Deadline" button above to pick completion date.';
      badgeColor = const Color(0xFFCA8A04);
    } else {
      stepTitle = 'READY TO SEND!';
      stepInstruction = 'Review slots and tap "FINALIZE & SEND" at bottom.';
      badgeColor = const Color(0xFF16A34A);
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      color: badgeColor.withOpacity(0.08),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: badgeColor, shape: BoxShape.circle),
            child: const Icon(Icons.touch_app, color: Colors.white, size: 16),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(stepTitle, style: TextStyle(fontWeight: FontWeight.bold, color: badgeColor, fontSize: 13)),
                Text(stepInstruction, style: const TextStyle(fontSize: 12, color: Color(0xFF475569))),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _VisibleDrawingToolbar extends StatelessWidget {
  final String? selectedShape;
  final bool isSelfSign;
  final ValueChanged<String> onShapeSelected;
  final DateTime? selectedDeadline;
  final VoidCallback onPickDeadline;

  const _VisibleDrawingToolbar({
    required this.selectedShape,
    required this.isSelfSign,
    required this.onShapeSelected,
    required this.selectedDeadline,
    required this.onPickDeadline,
  });

  static const _shapes = ['Rectangle', 'Text Box', 'Circle', 'Capsule'];

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            const Text(
              'TOOLS:',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF64748B)),
            ),
            const SizedBox(width: 8),
            ..._shapes.map((shape) {
              final bool isSelected = selectedShape == shape;
              return Padding(
                padding: const EdgeInsets.only(right: 6),
                child: FilterChip(
                  selected: isSelected,
                  label: Text(shape),
                  avatar: Icon(
                    isSelected ? Icons.check_circle : Icons.add_box_outlined,
                    size: 16,
                    color: isSelected ? Colors.white : const Color(0xFF2563EB),
                  ),
                  selectedColor: const Color(0xFF2563EB),
                  checkmarkColor: Colors.white,
                  labelStyle: TextStyle(
                    color: isSelected ? Colors.white : const Color(0xFF1E293B),
                    fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                    fontSize: 12,
                  ),
                  onSelected: (_) => onShapeSelected(shape),
                ),
              );
            }),
            if (!isSelfSign) ...[
              const SizedBox(width: 6),
              ActionChip(
                avatar: const Icon(Icons.calendar_month, size: 16, color: Color(0xFF2563EB)),
                label: Text(
                  selectedDeadline == null
                      ? 'Set Deadline'
                      : '${selectedDeadline!.day}/${selectedDeadline!.month}/${selectedDeadline!.year}',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF1E293B)),
                ),
                backgroundColor: const Color(0xFFF1F5F9),
                onPressed: onPickDeadline,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PlacedField {
  Rect rect;
  final String shape;
  String? assignedEmail;
  _PlacedField({required this.rect, required this.shape, this.assignedEmail});
}

String _slotLabelFor(String shape) {
  switch (shape) {
    case 'Text Box':
      return 'Text Input Slot';
    case 'Circle':
      return 'Initial Circle Slot';
    case 'Capsule':
      return 'Date Capsule Slot';
    case 'Rectangle':
    default:
      return 'Signature Space Slot';
  }
}

class _CanvasArea extends StatefulWidget {
  final CanvasMode mode;
  final bool isSelfSign;
  final String activeUserEmail;
  final bool hasDocument;
  final PlatformFile? file;
  final bool isPicking;
  final VoidCallback onImportPressed;
  final String? selectedShape;
  final VoidCallback onShapeConsumed;
  final ValueChanged<List<_PlacedField>>? onFieldsChanged;
  final ValueChanged<double>? onCanvasWidthChanged;

  const _CanvasArea({
    required this.mode,
    this.isSelfSign = false,
    this.activeUserEmail = '',
    required this.hasDocument,
    required this.file,
    required this.isPicking,
    required this.onImportPressed,
    required this.selectedShape,
    required this.onShapeConsumed,
    this.onFieldsChanged,
    this.onCanvasWidthChanged,
  });

  @override
  State<_CanvasArea> createState() => _CanvasAreaState();
}

class _CanvasAreaState extends State<_CanvasArea> {
  final List<_PlacedField> _fields = [];
  final GlobalKey _contentKey = GlobalKey();

  int? _assigningIndex;

  static const double _minFieldWidth = 70;
  static const double _minFieldHeight = 34;

  @override
  void didUpdateWidget(covariant _CanvasArea oldWidget) {
    super.didUpdateWidget(oldWidget);
    final documentChanged = oldWidget.file?.name != widget.file?.name;
    if ((oldWidget.hasDocument && !widget.hasDocument) || documentChanged) {
      _fields.clear();
      _assigningIndex = null;
      widget.onFieldsChanged?.call(List<_PlacedField>.from(_fields));
    }
  }

  Offset? _localFromGlobal(Offset globalPosition) {
    final box = _contentKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return null;
    return box.globalToLocal(globalPosition);
  }

  void _onCanvasTapUp(TapUpDetails details) {
    if (widget.mode != CanvasMode.creator || widget.selectedShape == null) return;
    final local = _localFromGlobal(details.globalPosition);
    if (local == null) return;

    double slotWidth = 140;
    double slotHeight = 55;

    if (widget.selectedShape == 'Text Box') {
      slotWidth = 160;
      slotHeight = 45;
    } else if (widget.selectedShape == 'Circle') {
      slotWidth = 70;
      slotHeight = 70;
    }

    final double left = (local.dx - slotWidth / 2).clamp(0.0, 3000.0);
    final double top = (local.dy - slotHeight / 2).clamp(0.0, 3000.0);

    setState(() {
      _fields.add(_PlacedField(
        rect: Rect.fromLTWH(left, top, slotWidth, slotHeight),
        shape: widget.selectedShape!,
        assignedEmail: widget.isSelfSign ? widget.activeUserEmail.trim().toLowerCase() : null,
      ));
    });

    widget.onShapeConsumed();
    widget.onFieldsChanged?.call(List<_PlacedField>.from(_fields));
  }

  void _moveField(int index, Offset delta) {
    setState(() => _fields[index].rect = _fields[index].rect.shift(delta));
  }

  void _resizeField(int index, Offset delta) {
    setState(() {
      final r = _fields[index].rect;
      final newWidth = (r.width + delta.dx).clamp(_minFieldWidth, 3000.0);
      final newHeight = (r.height + delta.dy).clamp(_minFieldHeight, 3000.0);
      _fields[index].rect = Rect.fromLTWH(r.left, r.top, newWidth, newHeight);
    });
  }

  void _removeField(int index) {
    setState(() {
      _fields.removeAt(index);
      if (_assigningIndex == index) _assigningIndex = null;
    });
    widget.onFieldsChanged?.call(List<_PlacedField>.from(_fields));
  }

  void _assignField(int index, String email) {
    setState(() {
      _fields[index].assignedEmail = email;
      _assigningIndex = null;
    });
    widget.onFieldsChanged?.call(List<_PlacedField>.from(_fields));
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.hasDocument) {
      return Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: const Color(0xFF6C757D),
          borderRadius: BorderRadius.circular(10),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: Center(
                  child: widget.mode == CanvasMode.creator
                      ? _ImportDocumentCard(
                    isPicking: widget.isPicking,
                    onSelectPressed: widget.onImportPressed,
                  )
                      : const _EmptyStateMessage(
                    icon: Icons.block,
                    title: "You don't have any document to sign.",
                    subtitle: null,
                    isWarning: true,
                  ),
                ),
              ),
            );
          },
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, outerConstraints) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          widget.onCanvasWidthChanged?.call(outerConstraints.maxWidth);
        });

        final Widget scrollableStack = SingleChildScrollView(
          child: Stack(
            key: _contentKey,
            clipBehavior: Clip.none,
            children: [
              SizedBox(
                width: outerConstraints.maxWidth,
                child: _DocumentPreview(file: widget.file, width: outerConstraints.maxWidth),
              ),
              for (int i = 0; i < _fields.length; i++)
                Positioned.fromRect(
                  rect: _fields[i].rect,
                  child: widget.mode == CanvasMode.creator
                      ? _creatorFieldBox(i)
                      : _signerFieldBox(i),
                ),
              if (_assigningIndex != null && !widget.isSelfSign)
                Builder(
                  builder: (context) {
                    const double popupWidth = 280;
                    const double horizontalPadding = 8;

                    final targetField = _fields[_assigningIndex!].rect;

                    double left = targetField.left;
                    final double maxLeft =
                        outerConstraints.maxWidth - popupWidth - horizontalPadding;
                    if (left > maxLeft) left = maxLeft;
                    if (left < horizontalPadding) left = horizontalPadding;

                    return Positioned(
                      left: left,
                      top: targetField.bottom + 6,
                      child: _AssignEmailPopup(
                        initialEmail: _fields[_assigningIndex!].assignedEmail,
                        onSubmit: (email) => _assignField(_assigningIndex!, email),
                        onCancel: () => setState(() => _assigningIndex = null),
                      ),
                    );
                  },
                ),
            ],
          ),
        );

        Widget content;
        if (widget.mode == CanvasMode.creator) {
          content = GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: _onCanvasTapUp,
            child: scrollableStack,
          );
        } else {
          content = scrollableStack;
        }

        return Container(
          width: double.infinity,
          clipBehavior: Clip.hardEdge,
          decoration: BoxDecoration(
            color: const Color(0xFF6C757D),
            borderRadius: BorderRadius.circular(10),
          ),
          child: content,
        );
      },
    );
  }

  Widget _signerFieldBox(int i) {
    final field = _fields[i];
    return GestureDetector(
      onPanUpdate: (details) => _moveField(i, details.delta),
      onLongPress: () => _removeField(i),
      child: Container(
        width: field.rect.width,
        height: field.rect.height,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: const Color(0xFF007BFF), width: 1.5),
          boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.15), blurRadius: 4, offset: const Offset(0, 2))],
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.draw, size: 14, color: Color(0xFF007BFF)),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                'Your Signature',
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF007BFF)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _creatorFieldBox(int i) {
    final field = _fields[i];
    final bool isAssigned = field.assignedEmail != null && field.assignedEmail!.isNotEmpty;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        SizedBox(
          width: field.rect.width,
          height: field.rect.height,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              GestureDetector(
                onTap: widget.isSelfSign ? null : () => setState(() => _assigningIndex = _assigningIndex == i ? null : i),
                onPanUpdate: (details) => _moveField(i, details.delta),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                  color: isAssigned ? const Color(0xFF1E293B) : const Color(0xFFDC2626),
                  child: Row(
                    children: [
                      Icon(
                        isAssigned ? Icons.check_circle : Icons.person_outline,
                        size: 13,
                        color: isAssigned ? const Color(0xFF22C55E) : Colors.white70,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          isAssigned ? field.assignedEmail! : 'Click to assign user',
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                          style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                        ),
                      ),
                      GestureDetector(
                        onTap: () => _removeField(i),
                        child: const Icon(Icons.close, size: 14, color: Colors.white),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: CustomPaint(
                  painter: _DashedRectPainter(color: const Color(0xFF007BFF), shape: field.shape),
                  child: ClipPath(
                    clipper: _FieldShapeClipper(field.shape),
                    child: Container(
                      color: const Color(0xFFFEF9C3),
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Text(
                        _slotLabelFor(field.shape),
                        textAlign: TextAlign.center,
                        overflow: TextOverflow.ellipsis,
                        maxLines: 2,
                        style: const TextStyle(color: Color(0xFF1D4ED8), fontWeight: FontWeight.bold, fontSize: 11),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        Positioned(
          right: -8,
          bottom: -8,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanUpdate: (details) => _resizeField(i, details.delta),
            child: Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: const Color(0xFF2563EB),
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
              ),
              child: const Icon(Icons.aspect_ratio, size: 12, color: Colors.white),
            ),
          ),
        ),
      ],
    );
  }
}

class _DashedRectPainter extends CustomPainter {
  final Color color;
  final String shape;
  const _DashedRectPainter({required this.color, required this.shape});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.4
      ..style = PaintingStyle.stroke;
    const dashWidth = 5.0;
    const dashSpace = 3.5;

    Path path;
    switch (shape) {
      case 'Circle':
        path = Path()..addOval(Rect.fromLTWH(0, 0, size.width, size.height));
        break;
      case 'Capsule':
        path = Path()
          ..addRRect(RRect.fromRectAndRadius(
            Rect.fromLTWH(0, 0, size.width, size.height),
            Radius.circular(size.height / 2),
          ));
        break;
      case 'Text Box':
      case 'Rectangle':
      default:
        path = Path()..addRect(Rect.fromLTWH(0, 0, size.width, size.height));
    }

    for (final metric in path.computeMetrics()) {
      double distance = 0;
      while (distance < metric.length) {
        final next = distance + dashWidth;
        canvas.drawPath(
          metric.extractPath(distance, next.clamp(0, metric.length)),
          paint,
        );
        distance = next + dashSpace;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRectPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.shape != shape;
}

class _FieldShapeClipper extends CustomClipper<Path> {
  final String shape;
  const _FieldShapeClipper(this.shape);

  @override
  Path getClip(Size size) {
    switch (shape) {
      case 'Circle':
        return Path()..addOval(Rect.fromLTWH(0, 0, size.width, size.height));
      case 'Capsule':
        return Path()
          ..addRRect(RRect.fromRectAndRadius(
            Rect.fromLTWH(0, 0, size.width, size.height),
            Radius.circular(size.height / 2),
          ));
      case 'Text Box':
      case 'Rectangle':
      default:
        return Path()..addRect(Rect.fromLTWH(0, 0, size.width, size.height));
    }
  }

  @override
  bool shouldReclip(covariant _FieldShapeClipper oldClipper) => oldClipper.shape != shape;
}

class _AssignEmailPopup extends StatefulWidget {
  final String? initialEmail;
  final ValueChanged<String> onSubmit;
  final VoidCallback onCancel;

  const _AssignEmailPopup({
    required this.initialEmail,
    required this.onSubmit,
    required this.onCancel,
  });

  @override
  State<_AssignEmailPopup> createState() => _AssignEmailPopupState();
}

class _AssignEmailPopupState extends State<_AssignEmailPopup> {
  late final TextEditingController _controller = TextEditingController(text: widget.initialEmail ?? '');

  List<Map<String, dynamic>> _allUsers = [];
  List<Map<String, dynamic>> _suggestions = [];
  bool _isLoadingUsers = true;
  bool _isValidating = false;

  @override
  void initState() {
    super.initState();
    _loadAllUsers();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _loadAllUsers() async {
    final result = await ApiService.getAllUsers();
    if (!mounted) return;
    setState(() {
      _allUsers = result["success"] == true
          ? List<Map<String, dynamic>>.from(result["users"] ?? [])
          : [];
      _isLoadingUsers = false;
    });
    _onQueryChanged(_controller.text);
  }

  String _emailOf(Map<String, dynamic> user) =>
      (user['email'] ?? user['Email'] ?? '').toString();

  void _onQueryChanged(String query) {
    final trimmed = query.trim().toLowerCase();
    if (trimmed.isEmpty) {
      setState(() => _suggestions = []);
      return;
    }

    setState(() {
      _suggestions = _allUsers.where((u) {
        final email = _emailOf(u).toLowerCase();
        final name = (u['name'] ?? u['Name'] ?? '').toString().toLowerCase();
        return email.contains(trimmed) || name.contains(trimmed);
      }).toList();
    });
  }

  void _pickSuggestion(Map<String, dynamic> user) {
    final email = _emailOf(user);
    _controller.text = email;
    _controller.selection = TextSelection.fromPosition(TextPosition(offset: email.length));
    setState(() => _suggestions = []);
  }

  Future<void> _submit() async {
    final value = _controller.text.trim();
    if (value.isEmpty) return;

    final normalized = value.toLowerCase();

    final matchesExistingAssignment =
        widget.initialEmail != null && widget.initialEmail!.trim().toLowerCase() == normalized;
    if (matchesExistingAssignment) {
      widget.onSubmit(value);
      return;
    }

    var users = _allUsers;
    if (_isLoadingUsers || users.isEmpty) {
      setState(() => _isValidating = true);
      final result = await ApiService.getAllUsers();
      if (!mounted) return;
      setState(() => _isValidating = false);
      users = result["success"] == true
          ? List<Map<String, dynamic>>.from(result["users"] ?? [])
          : <Map<String, dynamic>>[];
    }

    final isRegistered = users.any(
          (u) => _emailOf(u).trim().toLowerCase() == normalized,
    );

    if (isRegistered) {
      widget.onSubmit(value);
    } else {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('This user is not registered. Please pick an email from the suggestions.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: Container(
        width: 280,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0xFF007BFF)),
          boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.15), blurRadius: 10, offset: const Offset(0, 4))],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.search, size: 15, color: Color(0xFF007BFF)),
                SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'ASSIGN FIELD TO USER EMAIL:',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF007BFF)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _controller,
              autofocus: true,
              style: const TextStyle(fontSize: 13),
              decoration: InputDecoration(
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                hintText: 'Search users by name or email...',
                hintStyle: const TextStyle(fontSize: 11.5),
                border: const OutlineInputBorder(),
                suffixIcon: _isLoadingUsers
                    ? const Padding(
                  padding: EdgeInsets.all(10),
                  child: SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
                    : null,
              ),
              onChanged: _onQueryChanged,
              onSubmitted: (_) => _submit(),
            ),

            if (_suggestions.isNotEmpty) ...[
              const SizedBox(height: 6),
              Container(
                constraints: const BoxConstraints(maxHeight: 160),
                decoration: BoxDecoration(
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  itemCount: _suggestions.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final user = _suggestions[index];
                    final name = (user['name'] ?? '').toString();
                    final email = (user['email'] ?? '').toString();
                    return InkWell(
                      onTap: () => _pickSuggestion(user),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        child: Row(
                          children: [
                            const Icon(Icons.person_outline, size: 14, color: Color(0xFF64748B)),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (name.isNotEmpty)
                                    Text(
                                      name,
                                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF1E293B)),
                                    ),
                                  Text(
                                    email,
                                    style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],

            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(onPressed: widget.onCancel, child: const Text('Cancel')),
                const SizedBox(width: 4),
                ElevatedButton(
                  onPressed: _isValidating ? null : _submit,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF007BFF),
                    foregroundColor: Colors.white,
                  ),
                  child: _isValidating
                      ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                      : const Text('Assign'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DocumentPreview extends StatelessWidget {
  final PlatformFile? file;
  final double width;
  const _DocumentPreview({required this.file, required this.width});

  @override
  Widget build(BuildContext context) {
    final file = this.file;
    if (file == null) {
      return const SizedBox(
        height: 300,
        child: Center(
          child: Text('Document canvas will be render here ', style: TextStyle(color: Colors.white70)),
        ),
      );
    }

    final extension = (file.extension ?? '').toLowerCase();
    final bytes = file.bytes;

    if (extension == 'pdf' && bytes != null) {
      return PdfMultiPagePreview(bytes: bytes, width: width);
    }

    return SizedBox(
      height: 300,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.description, size: 48, color: Colors.white),
              const SizedBox(height: 12),
              Text(
                file.name,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
                overflow: TextOverflow.ellipsis,
                maxLines: 2,
              ),
              const SizedBox(height: 6),
              const Text(
                'Word document loaded LIve Preview is Only Available for pdf.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white70, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ImportDocumentCard extends StatelessWidget {
  final bool isPicking;
  final VoidCallback onSelectPressed;

  const _ImportDocumentCard({
    required this.isPicking,
    required this.onSelectPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.cloud_upload_outlined, size: 52, color: Colors.white),
          const SizedBox(height: 14),
          const Text(
            'No Document Active',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 20),
          ),
          const SizedBox(height: 6),
          const Text(
            'Select a PDF or Word file from your device to prepare it for signing.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white70, fontSize: 13),
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: isPicking ? null : onSelectPressed,
              icon: isPicking
                  ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
              )
                  : const Icon(Icons.description_outlined),
              label: Text(isPicking ? 'Opening file picker...' : 'Select PDF / Word file'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF007BFF),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                textStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
              ),
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            'or drop the file here',
            style: TextStyle(color: Colors.white54, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _EmptyStateMessage extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final bool isWarning;

  const _EmptyStateMessage({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.isWarning,
  });

  @override
  Widget build(BuildContext context) {
    if (isWarning) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 20),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFFDC2626), width: 1.5),
          ),
          child: Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFFDC2626), fontWeight: FontWeight.bold, fontSize: 15),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 56, color: Colors.white),
          const SizedBox(height: 14),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 20),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 6),
            Text(
              subtitle!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
          ],
        ],
      ),
    );
  }
}

class _SignBox {
  final String id;
  final double x, y, w, h;
  final String user;
  final String type;
  final double canvasWidth;
  String? signedContentType;
  String? signedContentData;

  _SignBox({
    required this.id,
    required this.x,
    required this.y,
    required this.w,
    required this.h,
    required this.user,
    required this.type,
    this.canvasWidth = 0,
    this.signedContentType,
    this.signedContentData,
  });

  factory _SignBox.fromJson(Map<String, dynamic> j) {
    double num_(dynamic a, [dynamic b]) {
      final v = a ?? b;
      if (v is num) return v.toDouble();
      return double.tryParse('$v') ?? 0;
    }

    return _SignBox(
      id: '${j['id'] ?? j['Id'] ?? ''}',
      x: num_(j['x'], j['left']),
      y: num_(j['y'], j['top']),
      w: num_(j['w'], j['width']),
      h: num_(j['h'], j['height']),
      user: '${j['user'] ?? j['assignedEmail'] ?? j['User'] ?? ''}',
      type: '${j['type'] ?? j['shape'] ?? j['Type'] ?? 'Rectangle'}',
      canvasWidth: num_(j['canvasWidth'] ?? j['CanvasWidth']),
      signedContentType: j['signedContentType']?.toString() ?? j['SignedContentType']?.toString(),
      signedContentData: j['signedContentData']?.toString() ?? j['SignedContentData']?.toString(),
    );
  }
}

enum _SignerLoadState { loading, error, notAssignee, alreadySigned, readyToSign }

class _AssignedDocumentSignerView extends StatefulWidget {
  final int documentId;
  final int currentUserId;
  final String currentUserEmail;
  final String currentUserName;
  final bool isSelfSign;

  const _AssignedDocumentSignerView({
    required this.documentId,
    required this.currentUserId,
    required this.currentUserEmail,
    required this.currentUserName,
    this.isSelfSign = false,
  });

  @override
  State<_AssignedDocumentSignerView> createState() => _AssignedDocumentSignerViewState();
}

class _AssignedDocumentSignerViewState extends State<_AssignedDocumentSignerView> {
  _SignerLoadState _state = _SignerLoadState.loading;
  String _errorMessage = '';

  Uint8List? _pdfBytes;
  List<_SignBox> _boxes = [];
  String _docName = 'Document';
  String? _deadline;

  String? _chosenType;
  String? _chosenData;
  bool _isChoiceConfirmed = false;
  bool _isVerifying = false;
  bool _isSaving = false;
  bool _isSubmittingFinal = false;
  bool _isDownloading = false;

  _SignBox? get _myBox {
    final String cleanMyEmail = widget.currentUserEmail.trim().toLowerCase();
    if (cleanMyEmail.isEmpty) return null;

    for (final b in _boxes) {
      final String cleanBoxEmail = b.user.trim().toLowerCase();
      if (cleanBoxEmail == cleanMyEmail) {
        return b;
      }
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _state = _SignerLoadState.loading);

    final statusResult = await ApiService.getSignerStatus(widget.documentId, widget.currentUserId);
    if (!mounted) return;

    if (statusResult["success"] != true) {
      setState(() {
        _state = _SignerLoadState.error;
        _errorMessage = statusResult["message"] ?? 'Could not check signing status.';
      });
      return;
    }

    final bool completed = statusResult["completed"] == true;

    final detailResult = await ApiService.getDocumentDetail(widget.documentId);
    if (!mounted) return;

    List<_SignBox> boxes = [];
    String docName = 'Document';
    String? deadline;

    if (detailResult["success"] == true) {
      final data = detailResult["data"] as Map<String, dynamic>;
      docName = (data['name'] ?? data['Name'] ?? 'Document').toString();
      final rawDeadline = data['deadline'] ?? data['Deadline'];
      deadline = rawDeadline?.toString();
      try {
        dynamic raw = data['boxesJson'] ?? data['BoxesJson'];
        if (raw is String && raw.isNotEmpty) {
          if (raw.startsWith('"') && raw.endsWith('"')) {
            raw = jsonDecode(raw);
          }
          raw = jsonDecode(raw);
        }
        if (raw is List) {
          boxes = raw.map((e) => _SignBox.fromJson(e as Map<String, dynamic>)).toList();
        }
      } catch (e) {
        debugPrint('Boxes parsing error: $e');
      }
    }

    final downloadResult = await ApiService.downloadDocumentBytes(widget.documentId);
    Uint8List? bytes;
    if (downloadResult["success"] == true && downloadResult["bytes"] != null) {
      bytes = downloadResult["bytes"] as Uint8List;
    }

    if (!mounted) return;

    final String cleanMyEmail = widget.currentUserEmail.trim().toLowerCase();
    final bool amIExplicitAssignee = boxes.any((b) => b.user.trim().toLowerCase() == cleanMyEmail);

    setState(() {
      _boxes = boxes;
      _docName = docName;
      _deadline = deadline;
      _pdfBytes = bytes;

      if (completed) {
        _state = _SignerLoadState.alreadySigned;
      } else if (!amIExplicitAssignee) {
        _state = _SignerLoadState.notAssignee;
      } else {
        _state = _SignerLoadState.readyToSign;
      }
    });
  }

  Uint8List? _safeDecodeBase64(String? data) {
    if (data == null || data.trim().isEmpty) return null;
    try {
      String clean = data.trim();
      if (clean.contains(',')) {
        clean = clean.split(',').last;
      }
      clean = clean.replaceAll(RegExp(r'\s+'), '');
      return base64Decode(clean);
    } catch (e) {
      debugPrint('Base64 decode error: $e');
      return null;
    }
  }

  Future<void> _downloadDoc() async {
    if (_isDownloading) return;
    setState(() => _isDownloading = true);

    final result = await ApiService.downloadDocumentBytes(widget.documentId).timeout(
      const Duration(seconds: 25),
      onTimeout: () => {
        "success": false,
        "message": "Download timed out. Please check your connection and try again.",
      },
    );

    if (!mounted) return;

    if (result["success"] != true || result["bytes"] == null) {
      setState(() => _isDownloading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(result["message"] ?? "Could not download file.")),
      );
      return;
    }

    try {
      final Uint8List originalBytes = result["bytes"] as Uint8List;
      final String header = String.fromCharCodes(originalBytes.take(4));
      final bool isValidPdf = header.startsWith('%PDF');

      final signedBoxes = _boxes.where((b) =>
      b.signedContentData != null && b.signedContentData!.trim().isNotEmpty).toList();

      Uint8List finalPdfBytes = originalBytes;

      if (isValidPdf && signedBoxes.isNotEmpty) {
        final stamped = await _stampSignaturesOnPdf(originalBytes, signedBoxes);
        if (stamped != null) {
          finalPdfBytes = stamped;
        } else {
          debugPrint('Stamping failed, falling back to original document bytes.');
        }
      }

      String safeName = '${DateTime.now().millisecondsSinceEpoch}_$_docName';
      if (!safeName.endsWith('.pdf')) safeName += '.pdf';

      final dir = await getApplicationDocumentsDirectory();
      final filePath = '${dir.path}/$safeName';
      final file = File(filePath);
      await file.writeAsBytes(finalPdfBytes);

      setState(() => _isDownloading = false);

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Downloaded "$_docName" successfully!')),
      );

      await OpenFile.open(filePath);
    } catch (e) {
      setState(() => _isDownloading = false);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Download failed: $e')),
      );
    }
  }

  /// Rasters every page of the original PDF and stamps each signed box onto
  /// the page it actually visually falls on — instead of always stamping
  /// onto page 1.
  ///
  /// The box coordinates (`box.x`/`box.y`) were captured against the same
  /// stacked-column layout that [PdfMultiPagePreview] renders: every page is
  /// scaled to the same width (`box.canvasWidth`), stacked vertically, with
  /// a fixed 10px gray divider between pages. So to find which page a box
  /// belongs to, we rebuild that same cumulative layout here and see where
  /// `box.y` falls.
  Future<Uint8List?> _stampSignaturesOnPdf(
      Uint8List originalPdfBytes, List<_SignBox> signedBoxes) async {
    try {
      final pages = await Printing.raster(originalPdfBytes, dpi: 72).toList();
      if (pages.isEmpty) return null;

      final double drawWidth = signedBoxes
          .map((b) => b.canvasWidth)
          .firstWhere((w) => w > 0, orElse: () => 0);

      // Pre-render every page's PNG bytes and compute its "display height"
      // in the same canvas coordinate space the boxes were placed in.
      final List<Uint8List> pagePngs = [];
      final List<double> pageDisplayHeights = [];
      for (final pageImage in pages) {
        final png = await pageImage.toPng();
        pagePngs.add(png);
        final double dw = drawWidth > 0 ? drawWidth : pageImage.width.toDouble();
        final double dh = dw * pageImage.height / pageImage.width;
        pageDisplayHeights.add(dh);
      }

      // Cumulative top offset of each page in the stacked-column space,
      // including the 10px divider PdfMultiPagePreview draws between pages.
      const double kPageGap = 10;
      final List<double> pageStartY = [];
      double cursor = 0;
      for (int i = 0; i < pageDisplayHeights.length; i++) {
        pageStartY.add(cursor);
        cursor += pageDisplayHeights[i] + kPageGap;
      }

      // Bucket each signed box into the page it visually falls on.
      final Map<int, List<_SignBox>> boxesByPage = {};
      for (final box in signedBoxes) {
        int pageIndex = 0;
        for (int i = 0; i < pageStartY.length; i++) {
          if (pageStartY[i] <= box.y) {
            pageIndex = i;
          } else {
            break;
          }
        }
        boxesByPage.putIfAbsent(pageIndex, () => []).add(box);
      }

      final Map<String, pw.MemoryImage> decodedImages = {};
      for (final box in signedBoxes) {
        if (box.signedContentType == 'image' && box.signedContentData != null) {
          final imgBytes = _safeDecodeBase64(box.signedContentData);
          if (imgBytes != null && imgBytes.isNotEmpty) {
            try {
              decodedImages[box.id] = pw.MemoryImage(imgBytes);
            } catch (e) {
              debugPrint('Failed to decode signature image for box ${box.id}: $e');
            }
          }
        }
      }

      final pdf = pw.Document();

      for (int i = 0; i < pages.length; i++) {
        final pageImage = pages[i];
        final bgImage = pw.MemoryImage(pagePngs[i]);
        final double dw = drawWidth > 0 ? drawWidth : pageImage.width.toDouble();
        final double scale = pageImage.width / dw;
        final double pageTop = pageStartY[i];
        final boxesHere = boxesByPage[i] ?? const <_SignBox>[];

        pdf.addPage(
          pw.Page(
            pageFormat: pdf_lib.PdfPageFormat(
              pageImage.width.toDouble(),
              pageImage.height.toDouble(),
            ),
            margin: pw.EdgeInsets.zero,
            build: (pw.Context context) {
              return pw.Stack(
                children: [
                  pw.Positioned.fill(child: pw.Image(bgImage, fit: pw.BoxFit.fill)),
                  for (final box in boxesHere)
                    pw.Positioned(
                      left: box.x * scale,
                      top: (box.y - pageTop) * scale,
                      child: pw.SizedBox(
                        width: (box.w > 0 ? box.w : 140) * scale,
                        height: (box.h > 0 ? box.h : 60) * scale,
                        child: decodedImages.containsKey(box.id)
                            ? pw.Image(decodedImages[box.id]!, fit: pw.BoxFit.contain)
                            : pw.Container(
                          alignment: pw.Alignment.center,
                          child: pw.Text(
                            box.signedContentData ?? '',
                            style: pw.TextStyle(
                              fontSize: 16 * (scale > 0 ? scale.clamp(0.5, 2.0) : 1.0),
                              fontWeight: pw.FontWeight.bold,
                              color: pdf_lib.PdfColors.black,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        );
      }

      return pdf.save();
    } catch (e) {
      debugPrint('PDF stamping error: $e');
      return null;
    }
  }

  void _chooseTypedSignature() {
    setState(() {
      _chosenType = 'text';
      _chosenData = widget.currentUserName.isNotEmpty ? widget.currentUserName : widget.currentUserEmail;
    });
  }

  Future<void> _pickAndVerifyImageSignature() async {
    final result = await FilePicker.pickFiles(type: FileType.image, withData: true);
    if (result == null || result.files.isEmpty) return;
    final fileBytes = result.files.single.bytes;
    if (fileBytes == null) return;

    final binarized = await binarizeSignatureImage(fileBytes);
    if (binarized == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not read that image. Please try a different file.')),
      );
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

    if (croppedBytes == null) return;

    final base64Image = 'data:image/png;base64,${base64Encode(croppedBytes)}';

    setState(() => _isVerifying = true);
    final verifyResult = await ApiService.verifySignature(
      userId: widget.currentUserId,
      documentId: widget.documentId,
      imageBase64: base64Image,
    );
    if (!mounted) return;
    setState(() => _isVerifying = false);

    if (verifyResult["success"] != true) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(verifyResult["message"] ?? 'Could not verify your signature right now.')),
      );
      return;
    }

    // Fixed verification parsing check
    final bool isVerified = verifyResult["verified"] == true || verifyResult["success"] == true;
    if (!isVerified) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('⚠️ This is not your registered signature. Please upload the image you saved at signup.'),
        ),
      );
      return;
    }

    setState(() {
      _chosenType = 'image';
      _chosenData = base64Image;
    });
  }

  void _backToChoice() {
    setState(() {
      _chosenType = null;
      _chosenData = null;
    });
  }

  Future<void> _confirmChoice() async {
    final box = _myBox;
    if (box == null || _chosenType == null || _chosenData == null) return;

    setState(() => _isSaving = true);
    final saveResult = await ApiService.saveSignedBox(
      documentId: widget.documentId,
      boxId: box.id,
      signedContentType: _chosenType!,
      signedContentData: _chosenData!,
      signedByUserId: widget.currentUserId,
      signedByName: widget.currentUserName,
    );
    if (!mounted) return;
    setState(() => _isSaving = false);

    if (saveResult["success"] != true) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(saveResult["message"] ?? 'Could not save your signature.')),
      );
      return;
    }

    setState(() {
      box.signedContentType = _chosenType;
      box.signedContentData = _chosenData;
      _isChoiceConfirmed = true;
    });
  }

  Future<void> _submitCompleted() async {
    setState(() => _isSubmittingFinal = true);
    final result = await ApiService.completeWorkflow(widget.documentId, widget.currentUserId).timeout(
      const Duration(seconds: 25),
      onTimeout: () => {
        "success": false,
        "message": "Request timed out. Please check your connection and try again.",
      },
    );
    if (!mounted) return;

    if (result["success"] == true) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('✓ Your signature was recorded.')),
      );

      // Trigger automatic download when Self Sign workflow finishes.
      // Keep _isSubmittingFinal true (spinner on) through the download too,
      // so the button doesn't look "stuck" with no visible progress while
      // the download itself is still in flight.
      if (widget.isSelfSign) {
        await _downloadDoc();
      }

      if (!mounted) return;
      setState(() => _isSubmittingFinal = false);
      Navigator.of(context).maybePop();
    } else {
      setState(() => _isSubmittingFinal = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(result["message"] ?? 'Could not update signature status on the server.')),
      );
    }
  }

  Widget _docPreview() {
    double requiredCanvasHeight = 350;
    if (_boxes.isNotEmpty) {
      for (final box in _boxes) {
        final boxBottom = box.y + box.h + 30;
        if (boxBottom > requiredCanvasHeight) {
          requiredCanvasHeight = boxBottom;
        }
      }
    }

    return Container(
      constraints: BoxConstraints(minHeight: requiredCanvasHeight),
      decoration: BoxDecoration(color: const Color(0xFF6C757D), borderRadius: BorderRadius.circular(10)),
      clipBehavior: Clip.hardEdge,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          _pdfBytes != null
              ? LayoutBuilder(
            builder: (context, c) => PdfMultiPagePreview(bytes: _pdfBytes!, width: c.maxWidth),
          )
              : SizedBox(
            height: requiredCanvasHeight,
            child: const Center(
              child: Text('Preview not available', style: TextStyle(color: Colors.white70)),
            ),
          ),
          for (final box in _boxes)
            Positioned(
              left: box.x,
              top: box.y,
              width: box.w,
              height: box.h,
              child: Container(
                alignment: Alignment.center,
                padding: const EdgeInsets.all(2),
                child: box.signedContentData != null && box.signedContentData!.isNotEmpty
                    ? (box.signedContentType == 'image'
                    ? Image.memory(
                  _safeDecodeBase64(box.signedContentData) ?? Uint8List(0),
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const Icon(Icons.broken_image, size: 20),
                )
                    : FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    box.signedContentData!,
                    style: const TextStyle(
                      fontStyle: FontStyle.italic,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Colors.black,
                    ),
                  ),
                ))
                    : Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF9C3).withOpacity(0.8),
                    border: Border.all(color: const Color(0xFF2563EB), width: 1.2),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        _slotLabelFor(box.type),
                        style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF1D4ED8)),
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (box.user.isNotEmpty)
                        Text(
                          box.user,
                          style: const TextStyle(fontSize: 9, color: Color(0xFF1E293B)),
                          overflow: TextOverflow.ellipsis,
                        ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _lockedOtherSignerRow(_SignBox b) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFFDEDED),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFDC2626).withOpacity(0.3)),
      ),
      child: Row(
        children: [
          const Icon(Icons.lock, size: 16, color: Color(0xFFDC2626)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Assigned to ${b.user} (locked)',
              style: const TextStyle(fontSize: 12, color: Color(0xFFDC2626), fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  Widget _signatureCard(_SignBox box) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: _isChoiceConfirmed ? const Color(0xFF16A34A) : const Color(0xFF007BFF),
          width: 1.5,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                _isChoiceConfirmed ? Icons.lock : Icons.edit_note,
                color: _isChoiceConfirmed ? const Color(0xFF16A34A) : const Color(0xFF007BFF),
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text('Your Signature', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_chosenType == null)
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _chooseTypedSignature,
                    icon: const Icon(Icons.edit, size: 18),
                    label: const Text('Type E-Sign'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _isVerifying ? null : _pickAndVerifyImageSignature,
                    icon: _isVerifying
                        ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                        : const Icon(Icons.upload_file, size: 18),
                    label: Text(_isVerifying ? 'Verifying...' : 'Upload Image'),
                  ),
                ),
              ],
            )
          else ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: _chosenType == 'text'
                  ? Text(
                _chosenData ?? '',
                style: const TextStyle(
                  fontStyle: FontStyle.italic,
                  fontSize: 26,
                  color: Color(0xFF0000FF),
                ),
              )
                  : Image.memory(
                _safeDecodeBase64(_chosenData) ?? Uint8List(0),
                height: 80,
              ),
            ),
            const SizedBox(height: 12),
            if (!_isChoiceConfirmed)
              Row(
                children: [
                  OutlinedButton(onPressed: _backToChoice, child: const Text('Back')),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: _isSaving ? null : _confirmChoice,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF16A34A),
                        foregroundColor: Colors.white,
                      ),
                      child: _isSaving
                          ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                          : const Text('Confirm'),
                    ),
                  ),
                ],
              )
            else ...[
              const Text(
                '✓ Saved and locked.',
                style: TextStyle(color: Color(0xFF16A34A), fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _isSubmittingFinal ? null : _submitCompleted,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF007BFF),
                    foregroundColor: Colors.white,
                  ),
                  child: _isSubmittingFinal
                      ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                      : Text(widget.isSelfSign ? 'Complete & Download Document' : 'Submit Completed Document'),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildLockedCreatorView() {
    final others = _boxes;
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(_docName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Color(0xFF1E293B))),
              ),
              IconButton(
                icon: _isDownloading
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.download, color: Color(0xFF2563EB)),
                tooltip: 'Download Document',
                onPressed: _downloadDoc,
              ),
            ],
          ),
          if (_deadline != null && _deadline!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 12),
              child: Text(
                '⏳ Deadline: $_deadline',
                style: const TextStyle(color: Color(0xFFCA8A04), fontWeight: FontWeight.bold, fontSize: 12),
              ),
            ),
          const Text(
            'This document is view-only — assigned to:',
            style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF1E293B)),
          ),
          const SizedBox(height: 8),
          if (others.isEmpty)
            const Text('No signers assigned.', style: TextStyle(color: Color(0xFF64748B)))
          else
            ...others.map(_lockedOtherSignerRow),
          const SizedBox(height: 16),
          _docPreview(),
        ],
      ),
    );
  }

  Widget _buildSigningView() {
    final box = _myBox;
    final otherBoxes = _boxes.where((b) => b.id != box?.id).toList();

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_deadline != null && _deadline!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                '⏳ Deadline: $_deadline',
                style: const TextStyle(color: Color(0xFFDC2626), fontWeight: FontWeight.bold, fontSize: 12),
              ),
            ),
          if (box == null)
            const _EmptyStateMessage(
              icon: Icons.block,
              title: "You don't have any document to sign.",
              subtitle: null,
              isWarning: true,
            )
          else
            _signatureCard(box),
          if (otherBoxes.isNotEmpty) ...[
            const SizedBox(height: 16),
            const Text(
              'Other signers on this document',
              style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF1E293B)),
            ),
            const SizedBox(height: 8),
            ...otherBoxes.map(_lockedOtherSignerRow),
          ],
          const SizedBox(height: 16),
          _docPreview(),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    switch (_state) {
      case _SignerLoadState.loading:
        return const Center(child: CircularProgressIndicator());
      case _SignerLoadState.error:
        return _EmptyStateMessage(icon: Icons.error_outline, title: _errorMessage, subtitle: null, isWarning: true);
      case _SignerLoadState.notAssignee:
        return _buildLockedCreatorView();
      case _SignerLoadState.alreadySigned:
        return SingleChildScrollView(
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFF16A34A)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.check_circle_outline, color: Color(0xFF16A34A), size: 28),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('✓ You have already signed this document.', style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF16A34A))),
                          SizedBox(height: 2),
                          Text('Waiting for other signers to complete it.', style: TextStyle(fontSize: 12, color: Color(0xFF64748B))),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: _isDownloading
                          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.download, color: Color(0xFF2563EB)),
                      tooltip: 'Download File',
                      onPressed: _downloadDoc,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              _docPreview(),
            ],
          ),
        );
      case _SignerLoadState.readyToSign:
        return _buildSigningView();
    }
  }
}