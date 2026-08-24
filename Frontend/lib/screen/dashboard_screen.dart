import 'dart:io';
import 'dart:typed_data';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path_provider/path_provider.dart';
import 'package:open_file/open_file.dart';

import 'package:docu_sign/services/api_services.dart';
import 'package:docu_sign/screen/canvas_workflow_screen.dart';
import 'package:docu_sign/screen/login_screen.dart';
import 'package:docu_sign/screen/signature_crop_screen.dart';
import 'package:docu_sign/screen/pdf_multi_page_preview_screen.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});
  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

enum DocStatus { completed, waitingForOthers, actionRequired }

class _DashSignBox {
  final String email;
  final bool isSigned;
  _DashSignBox({required this.email, required this.isSigned});
}

List<_DashSignBox> _parseDashBoxes(dynamic raw) {
  try {
    if (raw == null) return [];
    if (raw is String) {
      if (raw.isEmpty) return [];
      var decoded = jsonDecode(raw);
      if (decoded is String) decoded = jsonDecode(decoded);
      raw = decoded;
    }
    if (raw is List) {
      return raw.map((e) {
        final m = e as Map<String, dynamic>;
        final email = (m['assignedEmail'] ?? m['user'] ?? m['User'] ?? '').toString();
        final signedData = (m['signedContentData'] ?? m['SignedContentData'])?.toString();
        return _DashSignBox(
          email: email,
          isSigned: signedData != null && signedData.trim().isNotEmpty,
        );
      }).toList();
    }
  } catch (e) {
    debugPrint('Dashboard box parse error: $e');
  }
  return [];
}

class DocItem {
  final int id;
  final String name;
  final String size;
  final DocStatus status;
  final String date;
  final String senderName;
  final bool isSignedByUser;
  final bool isAssignee;

  DocItem({
    required this.id,
    required this.name,
    required this.size,
    required this.status,
    required this.date,
    required this.senderName,
    required this.isSignedByUser,
    required this.isAssignee,
  });

  factory DocItem.fromDetails({
    required Map<String, dynamic> json,
    required List<_DashSignBox> boxes,
    required int currentUserId,
    required String currentUserEmail,
  }) {
    final rawStatus = (json['status'] ?? json['Status'] ?? '').toString().toLowerCase().trim();
    final bool globallyCompleted = rawStatus.contains('completed') || rawStatus.contains('signed');
    final String cleanEmail = currentUserEmail.trim().toLowerCase();

    _DashSignBox? myBox;
    for (final b in boxes) {
      if (b.email.trim().toLowerCase() == cleanEmail) {
        myBox = b;
        break;
      }
    }

    final bool amAssignee = myBox != null;
    final bool haveISigned = myBox?.isSigned ?? false;

    DocStatus calculatedStatus;
    if (globallyCompleted) {
      calculatedStatus = DocStatus.completed;
    } else if (amAssignee && !haveISigned) {
      calculatedStatus = DocStatus.actionRequired;
    } else {
      calculatedStatus = DocStatus.waitingForOthers;
    }

    // Fallback to logged-in user name if sender info is missing
    final String actualSenderName = (json['senderName'] ?? json['SenderName'] ?? json['from'] ?? json['From'] ?? '').toString();

    return DocItem(
      id: json['id'] is int ? json['id'] as int : int.tryParse('${json['id']}') ?? 0,
      name: (json['name'] ?? json['Name'] ?? 'Document').toString(),
      size: json['size'] != null ? '${json['size']} KB' : '—',
      status: calculatedStatus,
      date: (json['date'] ?? json['Date'] ?? '').toString(),
      senderName: actualSenderName,
      isSignedByUser: haveISigned || globallyCompleted,
      isAssignee: amAssignee,
    );
  }
}

class _DashboardScreenState extends State<DashboardScreen> {
  static const blue = Color(0xFF2563EB);
  static const navy = Color(0xFF1E293B);
  static const grey = Color(0xFF64748B);
  static const border = Color(0xFFE2E8F0);
  static const bg = Color(0xFFF1F5F9);

  List<DocItem> docs = [];
  bool isLoading = true;
  int? userId;
  String userName = 'User';
  String userEmail = '';

  int? _deletingId;

  @override
  void initState() {
    super.initState();
    _loadSessionAndFetch();
  }

  Future<void> _loadSessionAndFetch() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;

    setState(() {
      userId = prefs.getInt('userId');
      userName = prefs.getString('name') ?? 'User';
      userEmail = prefs.getString('email') ?? '';
    });

    await _fetchDashboard();
  }

  Future<void> _fetchDashboard() async {
    if (userId == null) {
      setState(() => isLoading = false);
      return;
    }

    setState(() => isLoading = true);
    final result = await ApiService.getDashboard(userId!);
    if (!mounted) return;

    if (result["success"] != true) {
      setState(() => isLoading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(result["message"] ?? "Could not load your documents.")),
      );
      return;
    }

    final List<dynamic> list = result["data"] as List<dynamic>? ?? [];

    final items = await Future.wait(list.map((e) async {
      final json = e as Map<String, dynamic>;
      final id = json['id'] is int ? json['id'] as int : int.tryParse('${json['id']}') ?? 0;

      List<_DashSignBox> boxes = [];
      try {
        final detail = await ApiService.getDocumentDetail(id);
        if (detail["success"] == true) {
          final data = detail["data"] as Map<String, dynamic>;
          boxes = _parseDashBoxes(data['boxesJson'] ?? data['BoxesJson']);
        }
      } catch (e) {
        debugPrint('Could not load detail for doc $id: $e');
      }

      var item = DocItem.fromDetails(
        json: json,
        boxes: boxes,
        currentUserId: userId!,
        currentUserEmail: userEmail,
      );

      // If senderName is empty from backend mapping, default it to current user's short name
      if (item.senderName.isEmpty) {
        item = DocItem(
          id: item.id,
          name: item.name,
          size: item.size,
          status: item.status,
          date: item.date,
          senderName: userName,
          isSignedByUser: item.isSignedByUser,
          isAssignee: item.isAssignee,
        );
      }

      return item;
    }));

    if (!mounted) return;
    setState(() {
      docs = items;
      isLoading = false;
    });
  }

  int get waitingCount => docs.where((d) => d.status == DocStatus.waitingForOthers).length;
  int get actionCount => docs.where((d) => d.status == DocStatus.actionRequired).length;
  int get completedCount => docs.where((d) => d.status == DocStatus.completed).length;

  List<DocItem> get actionRequiredDocs =>
      docs.where((d) => d.status == DocStatus.actionRequired).toList();

  String statusLabel(DocStatus status) {
    switch (status) {
      case DocStatus.completed:
        return 'Completed';
      case DocStatus.waitingForOthers:
        return 'Waiting for others';
      case DocStatus.actionRequired:
        return 'Action Required';
    }
  }

  Color statusColor(DocStatus status) {
    switch (status) {
      case DocStatus.completed:
        return const Color(0xFF16A34A);
      case DocStatus.waitingForOthers:
        return const Color(0xFFCA8A04);
      case DocStatus.actionRequired:
        return const Color(0xFFDC2626);
    }
  }

  Color statusBg(DocStatus status) {
    switch (status) {
      case DocStatus.completed:
        return const Color(0xFFDCFCE7);
      case DocStatus.waitingForOthers:
        return const Color(0xFFFEF9C3);
      case DocStatus.actionRequired:
        return const Color(0xFFFEE2E2);
    }
  }

  void _openSignerMode({int? docId}) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => CanvasWorkflowScreen(
          mode: CanvasMode.signer,
          activeUserName: userName,
          activeUserEmail: userEmail,
          documentId: docId,
        ),
      ),
    ).then((_) => _fetchDashboard());
  }

  void _openCreatorMode({bool isSelfSign = false}) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => CanvasWorkflowScreen(
          mode: CanvasMode.creator,
          isSelfSign: isSelfSign,
          activeUserName: userName,
          activeUserEmail: userEmail,
        ),
      ),
    ).then((_) => _fetchDashboard());
  }

  // FIXED: Handles negative offsets, server time mismatches and shows "Just now" for fresh items
  String _getTimeAgo(String dateStr) {
    try {
      if (dateStr.isEmpty) return 'Just now';

      DateTime? dateTime = DateTime.tryParse(dateStr);
      if (dateTime == null) return dateStr;

      if (dateStr.endsWith('Z') || !dateTime.isUtc) {
        dateTime = dateTime.toLocal();
      }

      final Duration diff = DateTime.now().difference(dateTime);

      if (diff.isNegative || diff.inSeconds < 60) {
        return 'Just now';
      } else if (diff.inMinutes < 60) {
        return '${diff.inMinutes} ${diff.inMinutes == 1 ? 'minute' : 'minutes'} ago';
      } else if (diff.inHours < 24) {
        return '${diff.inHours} ${diff.inHours == 1 ? 'hour' : 'hours'} ago';
      } else if (diff.inDays < 30) {
        return '${diff.inDays} ${diff.inDays == 1 ? 'day' : 'days'} ago';
      } else {
        return '${diff.inDays} days ago';
      }
    } catch (e) {
      return 'Just now';
    }
  }

  Future<void> _confirmAndDelete(DocItem doc) async {
    if (_deletingId != null) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete document?'),
        content: Text(
          'Are you sure you want to delete "${doc.name}"? This will remove the workflow for everyone and cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete', style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    if (confirmed != true) return;
    if (!mounted) return;

    setState(() => _deletingId = doc.id);

    final result = await ApiService.deleteDocument(doc.id);

    if (!mounted) return;
    setState(() => _deletingId = null);

    if (result["success"] == true) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Document deleted.')),
      );
      await _fetchDashboard();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(result["message"] ?? 'Could not delete the document.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        elevation: 0,
        backgroundColor: Colors.white,
        titleSpacing: 12,
        title: RichText(
          text: const TextSpan(
            children: [
              TextSpan(
                text: 'Doc',
                style: TextStyle(color: navy, fontSize: 20, fontWeight: FontWeight.bold),
              ),
              TextSpan(
                text: 'Signer',
                style: TextStyle(color: blue, fontSize: 20, fontWeight: FontWeight.bold),
              ),
            ],
          ),
        ),
        actions: [
          CircleAvatar(
            backgroundColor: blue,
            radius: 16,
            child: Text(
              _initials(userName),
              style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            icon: const Icon(Icons.logout, color: Colors.redAccent),
            tooltip: 'Logout',
            onPressed: () async {
              final prefs = await SharedPreferences.getInstance();
              await prefs.clear();
              if (!mounted) return;
              Navigator.of(context).pushAndRemoveUntil(
                MaterialPageRoute(builder: (context) => const LoginScreen()),
                    (route) => false,
              );
            },
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _fetchDashboard,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              'Welcome, $userName!',
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: navy),
            ),
            const SizedBox(height: 4),
            const Text(
              'Track your contract files status and assign signature field mappings.',
              style: TextStyle(color: grey, fontSize: 13),
            ),
            const SizedBox(height: 20),

            _actionCard(
              icon: Icons.edit_document,
              title: 'Sign Received Document',
              subtitle: 'Open and sign documents sent to your email address.',
              onTap: () => _openSignerMode(),
            ),
            const SizedBox(height: 12),
            _actionCard(
              icon: Icons.how_to_reg,
              title: 'Get Signatures (Send to Others)',
              subtitle: 'Prepare a file, draw signature slots, and route it to other users.',
              onTap: () => _openCreatorMode(isSelfSign: false),
            ),
            const SizedBox(height: 12),
            _actionCard(
              icon: Icons.draw_rounded,
              title: 'Self Sign Document',
              subtitle: 'Upload a file to place your own signature and save directly.',
              onTap: () => _openCreatorMode(isSelfSign: true),
            ),

            const SizedBox(height: 24),

            const Text('Overview', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: navy)),
            const SizedBox(height: 10),
            Row(
              children: [
                _statTile('Waiting', waitingCount, const Color(0xFFCA8A04)),
                const SizedBox(width: 10),
                _statTile('Action Req.', actionCount, const Color(0xFFDC2626)),
                const SizedBox(width: 10),
                _statTile('Completed', completedCount, const Color(0xFF16A34A)),
              ],
            ),

            if (actionRequiredDocs.isNotEmpty) ...[
              const SizedBox(height: 24),
              Row(
                children: [
                  const Icon(Icons.assignment_late_outlined, color: Color(0xFF2563EB), size: 20),
                  const SizedBox(width: 6),
                  const Text(
                    'Pending Actions',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: navy),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFFDBEAFE),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      '${actionRequiredDocs.length}',
                      style: const TextStyle(
                        color: Color(0xFF2563EB),
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ...actionRequiredDocs.map(_needToSignCard),
            ],

            const SizedBox(height: 24),

            const Text(
              'Recent Document Workflows',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: navy),
            ),
            const SizedBox(height: 10),
            if (isLoading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (docs.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(
                  child: Text('No documents yet.', style: TextStyle(color: grey)),
                ),
              )
            else
              ...docs.map(_docCard),
          ],
        ),
      ),
    );
  }

  String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) return '?';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return (parts.first.substring(0, 1) + parts.last.substring(0, 1)).toUpperCase();
  }

  Widget _actionCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: border),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: blue.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: blue, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontWeight: FontWeight.bold, color: navy, fontSize: 15)),
                    const SizedBox(height: 4),
                    Text(subtitle, style: const TextStyle(color: grey, fontSize: 12)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: grey),
            ],
          ),
        ),
      ),
    );
  }

  Widget _statTile(String label, int count, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: border),
        ),
        child: Column(
          children: [
            Text('$count', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: color)),
            const SizedBox(height: 4),
            Text(label, style: TextStyle(fontSize: 11, color: grey), textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }

  Widget _needToSignCard(DocItem doc) {
    final String docTitle = doc.name;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF2563EB), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2563EB).withOpacity(0.08),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => _openSignerMode(docId: doc.id),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF2F2),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.edit_note_rounded,
                    color: Color(0xFFDC2626),
                    size: 26,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'ACTION REQUIRED: Signature Needed',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFFDC2626),
                          letterSpacing: 0.3,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        docTitle,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: navy,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Sender: ${doc.senderName}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: grey,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                ElevatedButton(
                  onPressed: () => _openSignerMode(docId: doc.id),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2563EB),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    elevation: 0,
                  ),
                  child: const Text(
                    'SIGN NOW',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _docCard(DocItem doc) {
    final bool isCompleted = doc.status == DocStatus.completed;
    final String timeAgo = _getTimeAgo(doc.date);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.02),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.picture_as_pdf_outlined, color: Colors.redAccent, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      doc.name,
                      style: const TextStyle(fontWeight: FontWeight.bold, color: navy, fontSize: 14),
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'ID: #${doc.id}  •  From: ${doc.senderName}',
                      style: const TextStyle(color: grey, fontSize: 11),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Text(
                '${doc.size}  •  $timeAgo',
                style: const TextStyle(color: grey, fontSize: 12, fontWeight: FontWeight.w500),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: statusBg(doc.status),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  statusLabel(doc.status),
                  style: TextStyle(color: statusColor(doc.status), fontSize: 11, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Divider(height: 1, color: Color(0xFFF1F5F9)),
          const SizedBox(height: 10),
          Row(
            children: [
              _smallBtn(
                doc.status == DocStatus.actionRequired ? Icons.draw : Icons.visibility,
                doc.status == DocStatus.actionRequired ? 'Tap to Sign' : 'View',
                doc.status == DocStatus.actionRequired ? const Color(0xFFDC2626) : blue,
                    () => _openSignerMode(docId: doc.id),
              ),
              const SizedBox(width: 8),

              if (isCompleted) ...[
                _smallBtn(
                  Icons.download_rounded,
                  'Download',
                  const Color(0xFF16A34A),
                      () => _openSignerMode(docId: doc.id),
                ),
                const SizedBox(width: 8),
              ],

              const Spacer(),

              _smallBtn(
                Icons.delete_outline,
                'Delete',
                Colors.redAccent,
                    () => _confirmAndDelete(doc),
                isLoading: _deletingId == doc.id,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _smallBtn(
      IconData icon,
      String label,
      Color color,
      VoidCallback onTap, {
        bool isLoading = false,
      }) {
    return InkWell(
      onTap: isLoading ? null : onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isLoading)
              SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2, color: color),
              )
            else
              Icon(icon, size: 14, color: color),
            const SizedBox(width: 4),
            Text(label, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}