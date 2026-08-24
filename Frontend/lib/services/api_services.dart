import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ApiService {
  static const String baseUrl = "https://192.168.137.1:44312/api";

  /// Returns an HTTP Client that bypasses SSL verification on Native (Android/iOS/Desktop)
  /// and uses standard Client on Web platform.
  static http.Client _getClient() {
    if (kIsWeb) {
      return http.Client();
    } else {
      final ioClient = HttpClient()
        ..badCertificateCallback = (cert, host, port) => true;
      return IOClient(ioClient);
    }
  }

  /// Utility to append standard JSON and Authorization headers dynamically
  static Future<Map<String, String>> _getHeaders({bool requireAuth = true}) async {
    final headers = <String, String>{
      "Content-Type": "application/json",
      "Accept": "application/json",
    };

    if (requireAuth) {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString("token");
      if (token != null && token.isNotEmpty) {
        headers["Authorization"] = "Bearer $token";
      }
    }

    return headers;
  }

  static Future<Map<String, dynamic>> login(String email, String password) async {
    final url = Uri.parse("$baseUrl/account/login");
    final client = _getClient();

    try {
      final headers = await _getHeaders(requireAuth: false);
      final response = await client.post(
        url,
        headers: headers,
        body: jsonEncode({"Email": email, "Password": password}),
      );

      final data = jsonDecode(response.body);

      if (response.statusCode == 200) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString("token", data["token"] ?? "");
        await prefs.setInt("userId", data["userId"] ?? 0);
        await prefs.setString("email", data["email"] ?? "");
        await prefs.setString("name", data["name"] ?? "");

        return {"success": true, "data": data};
      } else {
        return {"success": false, "message": data["message"] ?? "Login failed"};
      }
    } catch (e) {
      return {"success": false, "message": "Could not connect to server. Check your network/IP."};
    } finally {
      client.close();
    }
  }

  static Future<Map<String, dynamic>> googleLogin(String idToken) async {
    final url = Uri.parse("$baseUrl/account/google-login");
    final client = _getClient();

    try {
      final headers = await _getHeaders(requireAuth: false);
      final response = await client.post(
        url,
        headers: headers,
        body: jsonEncode({"IdToken": idToken}),
      );

      final data = jsonDecode(response.body);

      if (response.statusCode == 200) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString("token", data["token"] ?? "");
        await prefs.setInt("userId", data["userId"] ?? 0);
        await prefs.setString("email", data["email"] ?? "");
        await prefs.setString("name", data["name"] ?? "");

        return {"success": true, "data": data};
      } else {
        return {"success": false, "message": data["message"] ?? "Google login failed"};
      }
    } catch (e) {
      return {"success": false, "message": "Could not connect to server. Check your network/IP."};
    } finally {
      client.close();
    }
  }

  static Future<Map<String, dynamic>> downloadDocumentBytes(int documentId) async {
    final url = Uri.parse('$baseUrl/document/$documentId/download');
    final client = _getClient();

    try {
      final headers = await _getHeaders();
      final response = await client.get(url, headers: headers);

      if (response.statusCode == 200) {
        return {
          "success": true,
          "bytes": response.bodyBytes,
        };
      } else {
        String message = 'Could not download the file.';
        try {
          final data = jsonDecode(response.body);
          if (data is Map && data['message'] != null) message = data['message'];
        } catch (_) {}
        return {"success": false, "message": message};
      }
    } catch (e) {
      return {"success": false, "message": "Could not connect to server. Check your network/IP."};
    } finally {
      client.close();
    }
  }

  static Future<Map<String, dynamic>> deleteDocument(int documentId) async {
    final prefs = await SharedPreferences.getInstance();
    final int requesterId = prefs.getInt('userId') ?? 0;

    final url = Uri.parse('$baseUrl/document/delete');
    final client = _getClient();

    try {
      final headers = await _getHeaders();
      final response = await client.post(
        url,
        headers: headers,
        body: jsonEncode({
          "DocumentId": documentId,
          "RequesterId": requesterId,
        }),
      );

      if (response.statusCode == 200 || response.statusCode == 204) {
        return {"success": true, "message": "Document deleted."};
      } else {
        String message = 'Could not delete the document.';
        try {
          final data = jsonDecode(response.body);
          if (data is Map && (data['message'] != null || data['Message'] != null)) {
            message = data['message'] ?? data['Message'];
          }
        } catch (_) {}
        return {"success": false, "message": message};
      }
    } catch (e) {
      return {"success": false, "message": "Could not connect to server. Check your network/IP."};
    } finally {
      client.close();
    }
  }

  static Future<Map<String, dynamic>> getAllUsers() async {
    final url = Uri.parse('$baseUrl/account/users');
    final client = _getClient();

    try {
      final headers = await _getHeaders();
      final response = await client.get(url, headers: headers);

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final List<dynamic> rawUsers = data is Map ? (data['users'] ?? []) : (data as List);
        return {
          "success": true,
          "users": rawUsers.map((u) => Map<String, dynamic>.from(u)).toList(),
        };
      } else {
        return {"success": false, "users": [], "message": "Could not load users."};
      }
    } catch (e) {
      return {"success": false, "users": [], "message": "Network error: $e"};
    } finally {
      client.close();
    }
  }

  static Future<Map<String, dynamic>> getDashboard(int userId) async {
    final url = Uri.parse("$baseUrl/document/dashboard/$userId");
    final client = _getClient();

    try {
      final headers = await _getHeaders();
      final response = await client.get(url, headers: headers);
      final data = jsonDecode(response.body);

      if (response.statusCode == 200) {
        return {"success": true, "data": data};
      } else {
        return {"success": false, "message": "Could not load your documents."};
      }
    } catch (e) {
      return {"success": false, "message": "Could not connect to server. Check your network/IP."};
    } finally {
      client.close();
    }
  }

  static Future<Map<String, dynamic>> forgotPassword(String email) async {
    final url = Uri.parse('$baseUrl/forgot-password');
    final client = _getClient();

    try {
      final headers = await _getHeaders(requireAuth: false);
      final response = await client.post(
        url,
        headers: headers,
        body: jsonEncode({'Email': email}),
      );

      final data = jsonDecode(response.body);

      if (response.statusCode == 200) {
        return {
          "success": true,
          "message": data['message'] ?? 'If that email is registered, a reset link has been sent.',
        };
      } else {
        return {
          "success": false,
          "message": data is Map && data['message'] != null
              ? data['message']
              : 'Something went wrong. Please try again.',
        };
      }
    } catch (e) {
      return {
        "success": false,
        "message": "Network error: $e",
      };
    } finally {
      client.close();
    }
  }

  static Future<Map<String, dynamic>> saveWorkflow({
    required String name,
    required String deadline,
    required String status,
    required String boxesJson,
    required int senderId,
    String? pdfFileBase64,
  }) async {
    final url = Uri.parse("$baseUrl/document/save-workflow");
    final client = _getClient();

    try {
      final headers = await _getHeaders();
      final response = await client.post(
        url,
        headers: headers,
        body: jsonEncode({
          "Name": name,
          "Deadline": deadline,
          "Status": status,
          "BoxesJson": boxesJson,
          "SenderId": senderId,
          "PdfFileBase64": pdfFileBase64,
        }),
      );

      final data = jsonDecode(response.body);

      if (response.statusCode == 200) {
        return {"success": true, "documentId": data["documentId"]};
      } else {
        return {"success": false, "message": data["message"] ?? "Failed to save workflow"};
      }
    } catch (e) {
      return {"success": false, "message": "Could not connect to server. Check your network/IP."};
    } finally {
      client.close();
    }
  }

  static Future<Map<String, dynamic>> assignUsers(int documentId, List<String> emails) async {
    final url = Uri.parse("$baseUrl/workflow/assign");
    final client = _getClient();

    try {
      final headers = await _getHeaders();
      final response = await client.post(
        url,
        headers: headers,
        body: jsonEncode({
          "DocumentId": documentId,
          "Emails": emails,
        }),
      );

      final data = jsonDecode(response.body);

      if (response.statusCode == 200) {
        return {"success": true};
      } else {
        return {"success": false, "message": data["message"] ?? "Failed to assign signers"};
      }
    } catch (e) {
      return {"success": false, "message": "Could not connect to server. Check your network/IP."};
    } finally {
      client.close();
    }
  }

  static Future<Map<String, dynamic>> signup(
      String name,
      String email,
      String password,
      ) async {
    final url = Uri.parse("$baseUrl/account/signup");
    final client = _getClient();

    try {
      final headers = await _getHeaders(requireAuth: false);
      final response = await client.post(
        url,
        headers: headers,
        body: jsonEncode({"Name": name, "Email": email, "Password": password}),
      );

      final data = jsonDecode(response.body);

      if (response.statusCode == 200) {
        return {"success": true, "userId": data["userId"]};
      } else {
        return {"success": false, "message": data["message"] ?? data.toString()};
      }
    } catch (e) {
      return {"success": false, "message": "Could not connect to server. Check your network/IP."};
    } finally {
      client.close();
    }
  }

  static Future<Map<String, dynamic>> getDocumentDetail(int documentId) async {
    final url = Uri.parse("$baseUrl/document/final/$documentId");
    final client = _getClient();

    try {
      final headers = await _getHeaders();
      final response = await client.get(url, headers: headers);

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return {"success": true, "data": data};
      } else {
        return {"success": false, "message": "Could not load document details."};
      }
    } catch (e) {
      return {"success": false, "message": "Could not connect to server. Check your network/IP."};
    } finally {
      client.close();
    }
  }

  static Future<Map<String, dynamic>> getSignerStatus(int documentId, int userId) async {
    final url = Uri.parse("$baseUrl/workflow/signer-status/$documentId/$userId");
    final client = _getClient();

    try {
      final headers = await _getHeaders();
      final response = await client.get(url, headers: headers);

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return {
          "success": true,
          "completed": data["completed"] == true,
          "isAssignee": data["isAssignee"] == true,
        };
      } else {
        return {"success": false, "message": "Could not check signing status."};
      }
    } catch (e) {
      return {"success": false, "message": "Could not connect to server. Check your network/IP."};
    } finally {
      client.close();
    }
  }

  static Future<Map<String, dynamic>> verifySignature({
    required int userId,
    required int documentId,
    required String imageBase64,
  }) async {
    final url = Uri.parse("$baseUrl/workflow/verify-signature");
    final client = _getClient();

    try {
      final headers = await _getHeaders();
      final response = await client.post(
        url,
        headers: headers,
        body: jsonEncode({
          "UserId": userId,
          "DocumentId": documentId,
          "ImageBase64": imageBase64,
        }),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return {"success": true, "verified": data["verified"] == true};
      } else {
        return {"success": false, "message": "Could not verify your signature right now."};
      }
    } catch (e) {
      return {"success": false, "message": "Could not connect to server. Check your network/IP."};
    } finally {
      client.close();
    }
  }

  static Future<Map<String, dynamic>> saveSignedBox({
    required int documentId,
    required String boxId,
    required String signedContentType,
    required String signedContentData,
    required int signedByUserId,
    required String signedByName,
  }) async {
    final url = Uri.parse("$baseUrl/document/save-signed-box");
    final client = _getClient();

    try {
      final headers = await _getHeaders();
      final response = await client.post(
        url,
        headers: headers,
        body: jsonEncode({
          "DocumentId": documentId,
          "BoxId": boxId,
          "SignedContentType": signedContentType,
          "SignedContentData": signedContentData,
          "SignedByUserId": signedByUserId,
          "SignedByName": signedByName,
        }),
      );

      if (response.statusCode == 200) {
        return {"success": true};
      } else {
        return {"success": false, "message": "Could not save your signature to the server."};
      }
    } catch (e) {
      return {"success": false, "message": "Could not connect to server. Check your network/IP."};
    } finally {
      client.close();
    }
  }

  static Future<Map<String, dynamic>> completeWorkflow(int documentId, int userId) async {
    final url = Uri.parse("$baseUrl/workflow/complete");
    final client = _getClient();

    try {
      final headers = await _getHeaders();
      final response = await client.post(
        url,
        headers: headers,
        body: jsonEncode({"DocumentId": documentId, "UserId": userId}),
      );

      if (response.statusCode == 200) {
        return {"success": true};
      } else {
        return {"success": false, "message": "Could not update signature status on the server."};
      }
    } catch (e) {
      return {"success": false, "message": "Could not connect to server. Check your network/IP."};
    } finally {
      client.close();
    }
  }

  static Future<Map<String, dynamic>> saveProfile({
    required int userId,
    required String name,
    String? signatureBase64,
  }) async {
    final url = Uri.parse("$baseUrl/profile/save");
    final client = _getClient();

    try {
      final headers = await _getHeaders();
      final response = await client.post(
        url,
        headers: headers,
        body: jsonEncode({
          "UserId": userId,
          "Name": name,
          "UserDefaultSign": signatureBase64,
        }),
      );

      final data = jsonDecode(response.body);

      if (response.statusCode == 200) {
        return {"success": true};
      } else {
        return {"success": false, "message": data["message"] ?? data.toString()};
      }
    } catch (e) {
      return {"success": false, "message": "Could not save profile. Check your network/IP."};
    } finally {
      client.close();
    }
  }
}